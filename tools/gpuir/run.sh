#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/gpuir/run.sh -- gate gpuir: lib/gpu/ir on the host (language, optimizer, machine code), then mutants of the library, each of
#   which must turn its test red. Mutants run side by side.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
rc=0
build() { FIRNLIB="$1" "$FIRNC" --profile=app "tools/gpuir/$2.fi" -o "$3" > "$3.log" 2>&1; }
for t in test accuracy native stores divisors fuses; do
    build "$PWD/lib" $t "$T/$t" || { echo "FAIL  build $t"; grep -v '^warning' "$T/$t.log" | head -20; exit 1; }
done
"$T/test" || rc=1
"$T/accuracy" || rc=1
"$T/stores" || rc=1
"$T/divisors" || rc=1
"$T/fuses" || rc=1
"$T/native" "${RANDOM_PROGRAMS:-4000}" || rc=1
mutant() { # <test> <name> <file below lib/gpu/ir> <sed expression>
    local d="$T/$2"
    mkdir -p "$d/lib/gpu"; cp -r lib/gpu/ir "$d/lib/gpu/ir"
    sed -i "$4" "$d/lib/gpu/ir/$3"
    if cmp -s "lib/gpu/ir/$3" "$d/lib/gpu/ir/$3"; then echo "FAIL  mutant $2 changed nothing"
    elif ! build "$d/lib" "$1" "$d/$1"; then echo "FAIL  mutant $2 does not build"
    elif timeout 60 "$d/$1" > /dev/null 2>&1; then echo "FAIL  mutant $2 not noticed"
    else echo "OK    mutant $2 is red"; fi
}
{
    mutant fuses exactness opt/optimize.fi 's/if !(\*p).exact \&\& apply/if apply/' &
    mutant fuses readers opt/fuse.fi 's/ \&\& rt.ld32(readers, a as usize) == ONCE//' &
    mutant test scope verify.fi 's/if !open_scope(s, .*$//' &
    mutant test continue eval.fi 's/(\*m).paused\[d\] = (\*m).paused\[d\] | (\*m).exec/(*m).paused[d] = 0/' &
    mutant test bounds eval.fi 's/(at as u64) + 4 > len/at == 1/' &
    mutant test shift scalar.fi 's/let n: u32 = b & 31/let n: u32 = b \& 15/' &
    mutant accuracy polynomial opt/expand.fi 's/-0.142110556f/-0.142857143f/' &
    mutant native reuse opt/values.fi 's/ \&\& is_open(w, c - 1)//' &
    mutant native loopstate opt/values.fi 's/if code == op.OP_LOOP { forget_writes(w, n) }//' &
    mutant native lifetime regs/alloc.fi 's/stretch(a, v, shape.end((\*a).s, l - 1))//' &
    mutant stores lateshare regs/share.fi 's/ \&\& alloc.get((\*a).first, u) == i//' &
    mutant stores changedhost regs/share.fi 's/ || alloc.get((\*a).host, u) != 0//' &
    mutant native saved x86/gen.fi 's/transfer(g, set, false)/transfer(g, 0x8000, false)/' &
    mutant native retired x86/flow.fi 's/enc.vex(a, ins.ANDNPS, gen.EXEC, gen.S1, enc.reg(gen.EXEC))//' &
    mutant stores loopleft regs/live.fi 's/^    cover(l, behind(d), i, end)$//' &
    mutant native loopround regs/live.fi 's/^    cover(l, NOW, i, end)$//' &
    mutant native startzero regs/live.fi 's/^            put(l, 2, v, 1)$//' &
    mutant stores loststore opt/dead.fi 's/^        rt.st32((\*m).lost, prog.ins_imm.*$//' &
    mutant native lostblock opt/dead.fi 's/^    if code >= op.OP_IF .*$//' &
    mutant stores sameside opt/simplify.fi 's/(\*x).a, 2)/(*x).a, 1)/' &
    mutant stores tripscope opt/unroll.fi 's/if code == op.OP_ELSE || code == op.OP_ENDIF { forget_writes(x, at, s.end) }//' &
    mutant stores tripnext opt/unroll.fi 's/if code == op.OP_CONT { return NEXT }/if code == op.OP_CONT { return LEFT }/' &
    mutant stores tripcount opt/unroll.fi 's/^const MOST_TRIPS: u32 = 64/const MOST_TRIPS: u32 = 5/' &
    wait
    mutant native spanlife regs/alloc.fi 's/if v < (\*a).span \&\& i > (\*a).span .*//' &
    mutant native hoistload opt/hoist.fi 's/ \&\& (\*l).buffers)/)/' &
    mutant native hoistvalue opt/hoist.fi 's/if a != op.NONE \&\& .*//' &
    mutant native tablescope opt/tables.fi 's/if written \&\& !is_open(f, .*$//' &
    mutant native tableelse opt/tables.fi 's/if code == op.OP_ELSE || code == op.OP_CONTINUING { enter(f) }//' &
    mutant native tableorder opt/tables.fi 's/if state \& READ != 0 || moved/if moved/' &
    mutant native tableend opt/tables.fi 's/return prog.sel(dst, inside, row\[0\].*/return row[0]/' &
    mutant native pixelmask x86/pixels.fi 's/if (\*g).depth == 0 \&\& !(\*g).partial { v = /if true { v = /' &
    mutant divisors longfactor opt/divide.fi 's/if m \* (d as u64) - whole < .*{ return/if true { return/' &
    mutant divisors roundup opt/divide.fi 's/return prog.bin(p, op.OP_ISUB, right(p, op.OP_SAR, high, s), sign)/return right(p, op.OP_SAR, high, s)/' &
    mutant divisors oddlanes x86/arith.fi 's/^const ODD_LANES: u32 = 0xAA/const ODD_LANES: u32 = 0/' &
    mutant native packorder x86/arith.fi 's/0x0C040800, 0x0D050901, 0x0E060A02, 0x0F070B03, 0x0C/0x0C080400, 0x0D050901, 0x0E060A02, 0x0F070B03, 0x0C/' &
    mutant native allvalid x86/memory.fi 's/enc.vex(a, ins.TESTPS, gen.S2, 0, gen.word(g, ONES))/enc.vex(a, ins.TESTPS, gen.S2, 0, gen.word(g, 0))/' &
    mutant native tworoundings scalar.fi 's/bits(fused(f_of(a), f_of(b), f_of(c)))/bits(f_of(a) * f_of(b) + f_of(c))/' &
    wait
} > "$T/mutants"
sort "$T/mutants"
grep -q FAIL "$T/mutants" && rc=1
exit $rc
