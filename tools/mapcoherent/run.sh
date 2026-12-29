#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/mapcoherent/run.sh -- write() and MAP_SHARED see one file, across two processes, a machine kill and a reboot.
#
# usage: bash tools/mapcoherent/run.sh   (t_mapshape and t_mapfsx also run on Linux)
#        KEEP=<dir> keeps the serial logs.
#        KERNEL=<k.mb> takes an already built kernel; OLDREF=<ref> is the counter-proof kernel (empty: none).
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
. tools/lib/qemu.sh
. tools/lib/summary.sh; summary_begin MAPCOHERENT
export FIRNLIB="$PWD/lib"
OLDREF=${OLDREF-3d1f1ed74}
# Coherent mappings existed here already, but not for every shape of mapping.
SHAPEREF=${SHAPEREF-b795f4b0b}
HERE=tools/mapcoherent
D=$(mktemp -d)
trap 'summary_guard; [ -n "${KEEP:-}" ] && cp "$D"/*.ser "$KEEP"/; rm -rf "$D"; summary_exit_status || exit 1' EXIT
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
for t in mapcoherent mapshape mapfsx; do
    musl-gcc -O1 -Wno-unused-result -o "$D/t_$t" "$HERE/t_$t.c" || { echo "MAPCOHERENT: t_$t does not build"; exit 1; }
done
# SQLite is a pinned third-party source (tools/foreign/herkunft.sh), not part of the repository.
SQLITE_ZIP=${SQLITE_ZIP:-/root/fremdquellen/sqlite-amalgamation-3460000.zip}
unzip -q -j "$SQLITE_ZIP" '*/sqlite3.c' '*/sqlite3.h' -d "$D/sqlite" \
    && musl-gcc -static -O1 -I"$D/sqlite" -o "$D/t_mapwal" "$HERE/t_mapwal.c" "$D/sqlite/sqlite3.c" \
    || { echo "MAPCOHERENT: t_mapwal does not build (SQLITE_ZIP=$SQLITE_ZIP)"; exit 1; }
as --64 -o "$D/crt.o" kernel/user/crt.s
"$FIRNC" kernel/user/sh.fi -o "$D/sh.o" && ld -T kernel/user/user.ld --defsym=USER_ENTRY=_F0.u_start -o "$D/sh.elf" "$D/crt.o" "$D/sh.o" \
    || { echo "MAPCOHERENT: building sh failed"; exit 1; }
bash tools/mkfsfi/mkfs.sh build "$D/root.img" 65536 --v3 --inodes=256 --journal /bin/ /lib/ /w/ /proc/ /tmp/ \
    "/bin/sh=$D/sh.elf" "/bin/t_mapcoherent=$D/t_mapcoherent" "/bin/t_mapshape=$D/t_mapshape" "/bin/t_mapfsx=$D/t_mapfsx" "/bin/t_mapnop=$D/t_mapshape" "/bin/t_mapwal=$D/t_mapwal" \
    "/lib/ld-musl-x86_64.so.1=$LDSO" \
    > "$D/mkfs.log" 2>&1 || { echo "MAPCOHERENT: mkfs failed"; tail -5 "$D/mkfs.log"; exit 1; }

# guest <kernel> <image> <serial-log> <script> <line that ends the run>
# cache=unsafe: a loaded host can take over 10 s for one flush, which trips the guest's hang watchdog. Killing QEMU
# keeps the host page cache, so the reboot checks still see exactly what the guest wrote.
guest() {
    $QEMU_X86 "${KVM[@]}" -m 512 -smp 4 -kernel "$1" \
        -append "osum vfs nokbd nosched noproc nofs smpfrueh script=$4;exit" -serial "file:$3" -display none -no-reboot \
        -drive "file=$2,format=raw,if=ide,index=0,cache=unsafe" -device isa-debug-exit,iobase=0xf4,iosize=0x04 >/dev/null 2>&1 &
    local pid=$! left=3000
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
    guest "$1" "$D/$2.img" "$D/$2-1.ser" "/bin/t_mapshape;/bin/t_mapfsx;/bin/t_mapwal;/bin/t_mapcoherent" "mapcoherent.hold ready"
    guest "$1" "$D/$2.img" "$D/$2-2.ser" "/bin/t_mapfsx /w verify;/bin/t_mapwal /w verify;/bin/t_mapcoherent verify" "mapcoherent.verified"
    cat "$D/$2-1.ser" "$D/$2-2.ser" | tr -d '\r' | grep -a '^T map[a-z]*\.' | sed 's/^T //' > "$D/$2.res"
}

SHAPE="overlap_low_to_high overlap_high_to_low overlap_on_file big_maps ro_sees_write ro_sees_store mremap_returns
mremap_store_seen_by_read mremap_sees_write mremap_on_file sigbus_after_shrink tail_page_readable grown_reads_zero
grown_store_on_file sigbus_past_end write_extends_into_map extended_store_on_file exit_keeps_store readonly_stays_readonly
partial_unmap_keeps_rest exec_keeps_store"
CHECKS="$(printf 'mapcoherent.%s ' store_visible_to_read write_visible_to_map no_lost_write truncate_stays_cut \
    unlinked_map_writes_nowhere fsync_returns reboot_two_processes reboot_truncate reboot_next_file reboot_fsynced_store)
$(printf 'mapshape.%s ' $SHAPE)
$(printf 'mapfsx.%s ' ops_match_model file_matches_model fsync_returns model_saved reboot_same_bytes)
$(printf 'mapwal.%s ' setup writers integrity all_rows reboot_integrity reboot_all_rows)"
results "$D/new.mb" new
grep -ah '^T debug' "$D/new-1.ser" || true
for c in $CHECKS; do
    if grep -q "^$c PASS" "$D/new.res"; then ok "$c"; else bad "$c ($(grep "^$c " "$D/new.res" || echo "no line"))"; fi
done

# counterproof <ref> <check>... : the kernel of <ref> must not pass any of them
counterproof() {
    local ref=$1 c
    shift
    git worktree add --detach "$D/old" "$ref" > /dev/null 2>&1 || { bad "counter-proof: cannot check out $ref"; return; }
    build_kernel "$D/old" "$D/old.mb"
    git worktree remove --force "$D/old" > /dev/null 2>&1
    [ -s "$D/old.mb" ] || { bad "counter-proof: kernel of $ref does not build"; return; }
    results "$D/old.mb" old
    cp "$D/old.res" "$D/old-$ref.res"
    for c in "$@"; do
        if grep -q "^$c PASS" "$D/old.res"; then bad "counter-proof: $c passes on $ref"; else ok "counter-proof: $c does not pass on $ref"; fi
    done
    rm -f "$D/old.mb"
}

if [ -n "$OLDREF" ]; then
    counterproof "$OLDREF" mapcoherent.store_visible_to_read mapcoherent.no_lost_write mapcoherent.reboot_two_processes
    counterproof "$SHAPEREF" mapshape.big_maps mapshape.mremap_store_seen_by_read mapshape.sigbus_after_shrink
fi
# every check above, plus six counter-proofs
expected=$(echo $CHECKS | wc -w)
[ -n "$OLDREF" ] && expected=$((expected + 6))
summary_emit "$pass" "$fail" "$expected"
echo "MAPCOHERENT $pass passed, $fail failed"
[ "$fail" -eq 0 ]
