#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
. tools/lib/brand-env.sh
. tools/lib/firnenv.sh
. tools/lib/qemu.sh
. tools/lib/summary.sh
summary_begin WASMRES
trap summary_guard EXIT

export FIRNLIB="${FIRNLIB:-$ROOT/lib}"
D=${WASMRES_WORKDIR:-$(mktemp -d)}
mkdir -p "$D"
[ -n "${WASMRES_WORKDIR:-}" ] || trap 'rm -rf "$D"; summary_guard' EXIT

pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }

musl-gcc -O2 -s -static -o "$D/t_wasmres" tools/wasmres/t_wasmres.c \
    && ok "t_wasmres compiles" || { bad "t_wasmres compile"; summary_emit "$pass" "$fail"; exit 1; }

mkdir -p "$D/bin"
PROGS="sh echo"
bash tools/sync/build.sh "$D/bin" 0 $PROGS > "$D/prog.log" 2>&1 \
    && ok "guest shell builds" || { bad "guest shell build"; tail -10 "$D/prog.log"; summary_emit "$pass" "$fail"; exit 1; }

cat > "$D/s.sh" <<'EOS'
/bin/t_wasmres
EOS

bash tools/mkfsfi/mkfs.sh build "$D/disk.img" 12000 \
    /bin/ /t/ /tmp/ /proc/ /dev/ \
    /bin/sh="$D/bin/sh.elf" /bin/echo="$D/bin/echo.elf" \
    /bin/t_wasmres="$D/t_wasmres" /t/s.sh="$D/s.sh" > "$D/mkfs.log" 2>&1 \
    && ok "disk image builds" || { bad "disk image build"; tail -10 "$D/mkfs.log"; summary_emit "$pass" "$fail"; exit 1; }

run_vm() {
    local name=$1 kern=$2
    timeout 120 $QEMU_X86 -smp 2 -kernel "$kern" -m 512 \
        -append "osum vfs script=sh /t/s.sh;exit" \
        -serial "file:$D/ser-$name.txt" -display none -no-reboot \
        -drive "file=$D/disk.img,format=raw,if=ide,index=0" \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 >/dev/null 2>&1
    tr -cd '\11\12\15\40-\176' < "$D/ser-$name.txt" > "$D/klar-$name.txt"
}

verdict() {
    awk -v n="$2" '$1 == "WASMRES" && $2 == n { print $3; f=1; exit } END { if (!f) print "MISSING" }' "$1"
}

if [ -n "${WASMRES_KERNEL:-}" ]; then
    cp "$WASMRES_KERNEL" "$D/k-fix.img"
    ok "fixed kernel supplied"
else
    ./tools/build-kernel.sh "$D/k-fix.img" --stufe 0 > "$D/k-fix.log" 2>&1 \
        && ok "fixed kernel builds" || { bad "fixed kernel build"; tail -10 "$D/k-fix.log"; summary_emit "$pass" "$fail"; exit 1; }
fi

echo "== fixed kernel =="
run_vm fix "$D/k-fix.img"
grep -a "^WASMRES " "$D/klar-fix.txt" | sed 's/^/    /' || true
CHECKS="reserve_6g commit_initial guard_faults grow_incremental reguard_none overflow_rejected nonlifo_reuse unmap_clean
        sandbox_probe_enomem chromium_reserve_228g commit_above_64g decommit_fixed madvise_reserved"
for c in $CHECKS; do
    v=$(verdict "$D/klar-fix.txt" "$c")
    if [ "$v" = PASS ]; then ok "fix.$c"; else bad "fix.$c ($v)"; fi
done

if [ -z "${WASMRES_NOMUT:-}" ]; then
    build_mutant() {
        local name=$1 mode=$2
        local mt="$D/tree-$name"
        rm -rf "$mt"
        mkdir -p "$mt"
        for item in lib tools assets etc locale firn.toolchain; do
            [ -e "$ROOT/$item" ] && ln -sfn "$ROOT/$item" "$mt/$item"
        done
        cp -a "$ROOT/kernel" "$mt/kernel"
        python3 - "$mt/kernel/sys/sysmem.fi" "$mode" <<'PY'
import sys
p, mode = sys.argv[1], sys.argv[2]
s = open(p).read()
if mode == "nogap":
    old = "    let gap: u64 = res_find_gap(state, owner, len, procbase.LAZY_TOP)\n    if gap != 0 {\n        return res_place(state, owner, gap, len)\n    }"
    assert old in s, "nogap target missing"
    s = s.replace(old, "    // mutant: gap reuse disabled", 1)
elif mode == "nocommit":
    old = "        return res_protect(state, me, addr, pages, prot)"
    assert old in s, "nocommit target missing"
    s = s.replace(old, "        return sysuser.neg(errno.E_NOMEM)", 1)
elif mode == "nodecommit":
    old = "        return decommit_reserved(state, me, addr, pages)\n"
    assert old in s, "nodecommit target missing"
    s = s.replace(old, "        return sysuser.neg(errno.E_NOMEM)\n", 1)
open(p, "w").write(s)
PY
        ! cmp -s "$ROOT/kernel/sys/sysmem.fi" "$mt/kernel/sys/sysmem.fi" || return 1
        (cd "$mt" && bash tools/build-kernel.sh "$D/k-$name.img" --stufe 0) > "$D/k-$name.log" 2>&1
    }

    echo "== counter-proof 1: no gap reuse =="
    if build_mutant nogap nogap; then
        run_vm nogap "$D/k-nogap.img"
        v=$(verdict "$D/klar-nogap.txt" nonlifo_reuse)
        if [ "$v" = FAIL ]; then ok "counter.nogap nonlifo_reuse=FAIL"; else bad "counter.nogap nonlifo_reuse=$v"; fi
    else
        bad "counter.nogap kernel build"
        tail -10 "$D/k-nogap.log"
    fi

    echo "== counter-proof 2: reservation mprotect disabled =="
    if build_mutant nocommit nocommit; then
        run_vm nocommit "$D/k-nocommit.img"
        v=$(verdict "$D/klar-nocommit.txt" commit_initial)
        if [ "$v" = FAIL ]; then ok "counter.nocommit commit_initial=FAIL"; else bad "counter.nocommit commit_initial=$v"; fi
    else
        bad "counter.nocommit kernel build"
        tail -10 "$D/k-nocommit.log"
    fi

    echo "== counter-proof 3: no decommit path =="
    if build_mutant nodecommit nodecommit; then
        run_vm nodecommit "$D/k-nodecommit.img"
        v=$(verdict "$D/klar-nodecommit.txt" decommit_fixed)
        if [ "$v" = FAIL ]; then ok "counter.nodecommit decommit_fixed=FAIL"; else bad "counter.nodecommit decommit_fixed=$v"; fi
    else
        bad "counter.nodecommit kernel build"
        tail -10 "$D/k-nodecommit.log"
    fi
fi

summary_emit "$pass" "$fail"
summary_exit_status
