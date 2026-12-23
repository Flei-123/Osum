#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate: verify fpu.apply runs early (stage_core, right after IDT) so SSE movdqu
# emitted by firnc for >=16 B struct copies cannot #UD before graphics.
# Usage: bash tools/fpusse/run.sh
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
. tools/lib/qemu.sh
. tools/lib/firnenv.sh

if ! command -v qemu-system-x86_64 >/dev/null 2>&1; then
    echo "FPUSSE: skipped, qemu-system-x86_64 is not available"
    exit 0
fi

OLD_REF="${FPUSSE_OLD_REF:-1d3a6260c}"
TMPD=$(mktemp -d)
OLD_WT=""
cleanup() {
    if [ -n "$OLD_WT" ] && [ -d "$OLD_WT" ]; then
        git -C "$ROOT" worktree remove --force "$OLD_WT" >/dev/null 2>&1 || true
    fi
    rm -rf "$TMPD"
}
trap cleanup EXIT

pass=0
fail=0
ok()     { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad()    { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
has()    { grep -qaF -- "$2" "$1" && ok "$3" || bad "$3 -- '$2' missing"; }
hasnot() { grep -qaF -- "$2" "$1" && bad "$3 -- '$2' present" || ok "$3"; }
eq()     { if [ "$2" = "$3" ]; then ok "$1: $2"; else bad "$1: $2, expected $3"; fi; }

run_qemu() {
    local img=$1 append=$2 out=$3
    shift 3
    timeout 120 $QEMU_X86 -kernel "$img" -m 512 -append "$append" \
        -serial "file:$out" -display none -no-reboot "$@" \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 >/dev/null 2>&1
    return $?
}

check_cr4_bits() {
    local log=$1 mask=$2 want=$3 label=$4
    local val
    val=$(grep -aoE 'fpu: mode=[0-9]+  cr4=0x[0-9a-f]+' "$log" | head -1 \
        | grep -oE '0x[0-9a-f]+$')
    if [ -z "$val" ]; then
        bad "$label -- no 'fpu: ... cr4=' line"
        return
    fi
    if [ $(( val & mask )) -eq $(( want )) ]; then
        ok "$label (cr4=$val)"
    else
        bad "$label -- cr4=$val (masked $(printf '0x%x' $(( val & mask ))), expected $want)"
    fi
}

BASIS="nokbd nosched noproc nofs noring3"

echo "== 1. build kernel and verify static ELF pre-fpu.apply check =="
if bash tools/build-kernel.sh "$TMPD/k.img" --stufe 0 --testbed > "$TMPD/build.log" 2>&1; then
    ok "kernel built ($(stat -c%s "$TMPD/k.img") bytes)"
else
    bad "kernel build failed"
    tail -n 10 "$TMPD/build.log" | sed 's/^/        /'
    echo "FPUSSE: $pass passed, $fail failed"
    exit 1
fi

if python3 -I tools/fpusse/check_elf.py "$TMPD/k.img.elf" > "$TMPD/elf.out" 2>&1; then
    ok "static ELF check: $(head -n 1 "$TMPD/elf.out")"
else
    bad "static ELF check failed"
    sed 's/^/        /' "$TMPD/elf.out" | head -n 12
fi

echo "== 2. QEMU boot: hw_scan and wlan_probe with SSE enabled before graphics =="
rc=0
run_qemu "$TMPD/k.img" "$BASIS fakewlan fakequ iwlnative" "$TMPD/iwl.log" \
    -cpu max -device edu || rc=$?
eq "boot exit code (fakewlan fakequ iwlnative)" "$rc" 21
has "$TMPD/iwl.log" "iwl: hw_rev=" "wlan_probe found the AX201 testbed device"
hasnot "$TMPD/iwl.log" "*** EXCEPTION 6" "no #UD (EXCEPTION 6) during boot"
hasnot "$TMPD/iwl.log" "*** EXCEPTION" "no kernel exception during boot"
check_cr4_bits "$TMPD/iwl.log" 0x600 0x600 "CR4 has OSFXSR and OSXMMEXCPT set"

echo "== 3. QEMU boot: nofpu remains honoured with early fpu.apply =="
# The boot exit code is not checked: with SSE off the compiler's own movdqu struct copies
# #UD later in boot (e.g. inputclass.ops_of), so only the state before the report matters.
run_qemu "$TMPD/k.img" "$BASIS nofpu" "$TMPD/nofpu.log" -cpu max || true
has "$TMPD/nofpu.log" "fpu: mode=0" "nofpu keeps FPU disabled"
check_cr4_bits "$TMPD/nofpu.log" 0x40600 0x0 "nofpu leaves CR4 OSFXSR/OSXMMEXCPT/OSXSAVE clear"
sed '/fpu: mode=0/q' "$TMPD/nofpu.log" > "$TMPD/nofpu-pre.log"
hasnot "$TMPD/nofpu-pre.log" "*** EXCEPTION 6" "nofpu reaches fpu report without pre-graphics #UD"

echo "== 4. counter-proof: pre-fix commit $OLD_REF must fail static and runtime checks =="
OLD_WT="$TMPD/old"
if git -C "$ROOT" worktree add --detach "$OLD_WT" "$OLD_REF" > "$TMPD/old-wt.log" 2>&1; then
    ok "checked out pre-fix worktree $OLD_REF"
    if (cd "$OLD_WT" && bash tools/build-kernel.sh "$TMPD/old.img" --stufe 0 --testbed) \
        > "$TMPD/old-build.log" 2>&1; then
        ok "built pre-fix kernel ($OLD_REF)"
        if python3 -I tools/fpusse/check_elf.py "$TMPD/old.img.elf" > "$TMPD/old-elf.out" 2>&1; then
            bad "counter-proof: static ELF check accepted pre-fix kernel $OLD_REF"
        else
            ok "counter-proof: static ELF check rejects pre-fix kernel ($(head -n 1 "$TMPD/old-elf.out"))"
        fi
        rc=0
        run_qemu "$TMPD/old.img" "$BASIS fakewlan fakequ iwlnative" "$TMPD/old-iwl.log" \
            -cpu max -device edu || rc=$?
        if grep -qaF "*** EXCEPTION 6" "$TMPD/old-iwl.log" || grep -qaF "vector=6" "$TMPD/old-iwl.log"; then
            ok "counter-proof: pre-fix kernel hits #UD (EXCEPTION 6) in hw_scan before graphics"
        else
            bad "counter-proof: pre-fix kernel did not hit #UD (rc=$rc)"
        fi
    else
        bad "failed to build pre-fix kernel $OLD_REF"
        tail -n 10 "$TMPD/old-build.log" | sed 's/^/        /'
    fi
else
    bad "cannot check out pre-fix worktree $OLD_REF"
fi

echo
echo "FPUSSE: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
