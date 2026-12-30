#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/kstack/static.sh -- the kernel stack budget without a boot (README.md).
#
# 1. The sources: assembler on the frame has a function of its own, CPUID one module (frameasm.py).
# 2. A built kernel: largest frame, deepest interrupt, worst case of a task (depth.py).
# 3. Counter-proofs: small samples for every rule go red.
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
. tools/lib/tmpdir.sh
D=$(mktemp -d)
osum_tmp_guard "${1:-}" "$D"
pass=0
fail=0
ok() { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }

expect() {
    local name=$1 want=$2 needle=$3 out rc
    shift 3
    out=$("$@" 2>&1); rc=$?
    if [ "$rc" -eq "$want" ] && grep -q -- "$needle" <<< "$out"; then ok "$name"
    else bad "$name (rc=$rc: $(head -3 <<< "$out" | tr '\n' ' '))"; fi
}

source_sample() {
    rm -rf "$D/t"
    mkdir -p "$D/t/$(dirname "$1")"
    cat > "$D/t/$1"
}

kernel_sample() {
    { echo ".globl _start"; echo "_start: ret"; cat; } > "$D/sample.s"
    as --64 -o "$D/sample.o" "$D/sample.s" && ld -o "$D/sample.elf" "$D/sample.o"
}

FRAMEASM=(python3 -I "$ROOT/tools/kstack/frameasm.py" --root)
DEPTH=(python3 -I "$ROOT/tools/kstack/depth.py" --tree "$ROOT")

echo "== 1. sources =="
expect "no embeddable function works on the frame, CPUID has one home" 0 "a function of its own" "${FRAMEASM[@]}" "$ROOT"

echo "== 2. built kernel =="
if [ -z "${KSTACK_ELF:-}" ]; then
    tools/build-kernel.sh "$D/kernel.img" --stufe 0 --testbed > "$D/build.log" 2>&1 || { tail -5 "$D/build.log"; bad "kernel builds"; }
    KSTACK_ELF=$D/kernel.img.elf
fi
"${DEPTH[@]}" "$KSTACK_ELF" | tee "$D/budget"
[ "$(grep -c '^fits' "$D/budget")" = 3 ] && ok "frames, interrupts and tasks fit" || bad "over the stack budget"

echo "== 3. counter-proofs =="
source_sample kernel/arch/msr.fi <<'FI'
fn rd(index: u64) -> bool {
    asm("call rax", in("rax") index, clobber("memory"))
}
FI
expect "call in an embeddable helper is caught" 1 "msr.fi:2: rd works on the frame" "${FRAMEASM[@]}" "$D/t"
source_sample lib/x/leaf.fi <<'FI'
#[no_inline]
fn leaf() -> u64 {
    return asm("push rbx\ncpuid\npop rbx", out("rax"))
}
FI
expect "CPUID outside its module is caught" 1 "leaf.fi:3: leaf runs CPUID itself" "${FRAMEASM[@]}" "$D/t"
source_sample kernel/arch/plain.fi <<'FI'
fn flags() -> u64 {
    return asm("pushfq\npop rax\ncli", out("rax"))
}
fn own_cpu() -> u64 {
    return asm("mov rax, qword ptr gs:[224]", out("rax"))
}
fn stack() -> u64 {
    return asm("1:\nmov rax, rsp\njnz 1b", out("rax"))
}
FI
expect "assembler that leaves the frame alone passes" 0 "a function of its own" "${FRAMEASM[@]}" "$D/t"

kernel_sample <<'S'
isr0: sub $0x100, %rsp; call work; ret
work: sub $0x2000, %rsp; ret
entry: sub $0x5000, %rsp; call *%rax; ret
S
expect "small sample fits" 0 "fits  task" "${DEPTH[@]}" "$D/sample.elf"
kernel_sample <<'S'
isr0: ret
entry: sub $0x10600, %rsp; ret
S
expect "one giant frame is caught" 1 "over  largest frame: 67.*entry" "${DEPTH[@]}" "$D/sample.elf"
kernel_sample <<'S'
isr0: sub $0x4000, %rsp; call first; ret
first: sub $0x4000, %rsp; call second; ret
second: sub $0x1000, %rsp; ret
S
expect "an interrupt deeper than its stack is caught" 1 "over  interrupt: 36.*isr0" "${DEPTH[@]}" "$D/sample.elf"
kernel_sample <<'S'
isr0: sub $0x4000, %rsp; ret
entry: sub $0x5000, %rsp; call inner; ret
inner: sub $0x5000, %rsp; call *%rax; ret
target: sub $0x5000, %rsp; call deeper; ret
deeper: sub $0x5000, %rsp; call bottom; call target; ret
bottom: sub $0x5000, %rsp; call last; ret
last: sub $0x5000, %rsp; ret
S
expect "a chain through a pointer into a cycle, with an interrupt on top, is caught" 1 "over  task: 139.*inner -> target + isr0" "${DEPTH[@]}" "$D/sample.elf"

echo "kstackstatic: $pass/$fail OK/FAIL"
[ "$fail" = 0 ]
