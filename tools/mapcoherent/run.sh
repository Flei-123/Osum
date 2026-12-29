#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/mapcoherent/run.sh -- write() and MAP_SHARED see one file, across two processes, a machine kill and a reboot.
#
# usage: bash tools/mapcoherent/run.sh
#        KERNEL=<k.mb> takes an already built kernel; OLDREF=<ref> is the counter-proof kernel (empty: none).
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
. tools/lib/qemu.sh
. tools/lib/summary.sh; summary_begin MAPCOHERENT
export FIRNLIB="$PWD/lib"
OLDREF=${OLDREF-3d1f1ed74}
HERE=tools/mapcoherent
D=$(mktemp -d)
trap 'summary_guard; rm -rf "$D"; summary_exit_status || exit 1' EXIT
trap 'exit 1' HUP INT TERM
pass=0
fail=0
ok() { echo "  ok   $1"; pass=$((pass + 1)); }
bad() { echo "  FAIL $1"; fail=$((fail + 1)); }
KVM=(); [ -w /dev/kvm ] && KVM=(-accel kvm -cpu host)

build_kernel() { # <srcdir> <out.mb>
    (cd "$1" && bash tools/build-kernel.sh "$2" --stufe 0) > "$2.log" 2>&1
}

if [ -n "${KERNEL:-}" ]; then
    cp "$KERNEL" "$D/new.mb"
else
    build_kernel "$PWD" "$D/new.mb" || { echo "MAPCOHERENT: kernel build failed"; tail -8 "$D/new.mb.log"; exit 1; }
fi
LDSO=$(readlink -f /lib/ld-musl-x86_64.so.1)
musl-gcc -O1 -Wno-unused-result -o "$D/t_mapcoherent" "$HERE/t_mapcoherent.c" || { echo "MAPCOHERENT: test program does not build"; exit 1; }
as --64 -o "$D/crt.o" kernel/user/crt.s
"$FIRNC" kernel/user/sh.fi -o "$D/sh.o" && ld -T kernel/user/user.ld --defsym=USER_ENTRY=_F0.u_start -o "$D/sh.elf" "$D/crt.o" "$D/sh.o" \
    || { echo "MAPCOHERENT: building sh failed"; exit 1; }
bash tools/mkfsfi/mkfs.sh build "$D/root.img" 65536 --v3 --inodes=256 --journal /bin/ /lib/ /w/ /proc/ /tmp/ \
    "/bin/sh=$D/sh.elf" "/bin/t_mapcoherent=$D/t_mapcoherent" "/lib/ld-musl-x86_64.so.1=$LDSO" \
    > "$D/mkfs.log" 2>&1 || { echo "MAPCOHERENT: mkfs failed"; tail -5 "$D/mkfs.log"; exit 1; }

# guest <kernel> <image> <serial-log> <script> <line that ends the run>
guest() {
    $QEMU_X86 "${KVM[@]}" -m 512 -smp 4 -kernel "$1" \
        -append "osum vfs nokbd nosched noproc nofs smpfrueh script=$4;exit" -serial "file:$3" -display none -no-reboot \
        -drive "file=$2,format=raw,if=ide,index=0" -device isa-debug-exit,iobase=0xf4,iosize=0x04 >/dev/null 2>&1 &
    local pid=$! left=1200
    while [ "$left" -gt 0 ] && kill -0 "$pid" 2>/dev/null && ! grep -aq "$5" "$3" 2>/dev/null; do
        sleep 0.1
        left=$((left - 1))
    done
    # A hard kill on purpose: nothing unmaps or syncs after the marker line.
    sleep 0.5
    kill -9 "$pid" 2>/dev/null
    wait "$pid" 2>/dev/null
}

# results <kernel> <tag>: both boots, one "T name PASS|FAIL" line per check
results() {
    cp --sparse=always "$D/root.img" "$D/$2.img"
    guest "$1" "$D/$2.img" "$D/$2-1.ser" "/bin/t_mapcoherent" "mapcoherent.hold ready"
    guest "$1" "$D/$2.img" "$D/$2-2.ser" "/bin/t_mapcoherent verify" "mapcoherent.verified"
    cat "$D/$2-1.ser" "$D/$2-2.ser" | tr -d '\r' | grep -a '^T mapcoherent\.' | sed 's/^T mapcoherent\.//' > "$D/$2.res"
}

CHECKS="store_visible_to_read write_visible_to_map no_lost_write truncate_stays_cut unlinked_map_writes_nowhere fsync_returns
reboot_two_processes reboot_truncate reboot_next_file reboot_fsynced_store"
results "$D/new.mb" new
grep -ah '^T debug' "$D/new-1.ser" || true
for c in $CHECKS; do
    if grep -q "^$c PASS" "$D/new.res"; then ok "$c"; else bad "$c ($(grep "^$c " "$D/new.res" || echo "no line"))"; fi
done

if [ -n "$OLDREF" ]; then
    git worktree add --detach "$D/old" "$OLDREF" > /dev/null 2>&1 || { echo "MAPCOHERENT: cannot check out $OLDREF"; exit 1; }
    build_kernel "$D/old" "$D/old.mb"
    git worktree remove --force "$D/old" > /dev/null 2>&1
    if [ -s "$D/old.mb" ]; then
        results "$D/old.mb" old
        for c in store_visible_to_read no_lost_write reboot_two_processes; do
            if grep -q "^$c PASS" "$D/old.res"; then bad "counter-proof: $c passes on $OLDREF"; else ok "counter-proof: $c does not pass on $OLDREF"; fi
        done
    else
        bad "counter-proof: kernel of $OLDREF does not build"
    fi
fi
summary_emit "$pass" "$fail" 13
echo "MAPCOHERENT $pass passed, $fail failed"
[ "$fail" -eq 0 ]
