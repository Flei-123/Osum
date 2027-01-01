#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/gpueu/run.sh -- gate gpueu: the compiler for Intel shader cores (lib/gpu/eu) on the host. A simulated core runs what it writes,
#   Mesa's tools check the encoding, and mutants of the library must turn a test red.
#   Without the Mesa reference (tools/gpuref/build.sh) the encoding is not checked and the gate says so.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
rc=0
build() { FIRNLIB="$1" "$FIRNC" --profile=app "tools/gpueu/$2.fi" -o "$3" > "$3.log" 2>&1; }
for t in random stages primitives patches samples uniforms storage tiles widths device triangles between precision; do
    build "$PWD/lib" $t "$T/$t" || { echo "FAIL  build $t"; grep -A4 '^error' "$T/$t.log" | head -20; exit 1; }
done
"$T/stages" || rc=1
"$T/primitives" || rc=1
"$T/patches" || rc=1
"$T/samples" || rc=1
"$T/uniforms" || rc=1
"$T/storage" || rc=1
"$T/tiles" || rc=1
"$T/widths" || rc=1
"$T/random" "${RANDOM_PROGRAMS:-3000}" 1 60 | tail -12 || rc=1
"$T/random" 600 100000 200 | tail -12 || rc=1
if tools/gpuref/inside.sh "$T" true 2> "$T/skip"; then
    bash tools/gpueu/encode.sh || rc=1
    bash tools/gpueu/listing.sh || rc=1
    bash tools/gpueu/jobs.sh "$T" || rc=1
else cat "$T/skip"; fi
mutant() { # <test> <name> <file below lib/gpu/eu> <sed expression>
    local d="$T/$2"
    mkdir -p "$d"; cp -r lib "$d/lib"
    sed -i "$4" "$d/lib/gpu/eu/$3"
    if cmp -s "lib/gpu/eu/$3" "$d/lib/gpu/eu/$3"; then echo "FAIL  mutant $2 changed nothing"
    elif ! build "$d/lib" "$1" "$d/$1"; then echo "FAIL  mutant $2 does not build"
    else
        timeout 300 "$d/$1" 800 1 60 > /dev/null 2>&1
        case $? in
            0) echo "FAIL  mutant $2 not noticed" ;;
            124) echo "FAIL  mutant $2 took too long" ;; # a busy server is no proof
            *) echo "OK    mutant $2 is red" ;;
        esac
    fi
    rm -rf "$d"
}
{
    mutant random joinnop flow.fi 's/if (\*s).join != inst.NO_LABEL { return (\*s).join }//' &
    mutant random elseend flow.fi 's/if !(\*s).in_else \&\& .*mid }$//' &
    mutant random continuing lower.fi 's/if c == op.OP_CONT { copy.*$//' &
    mutant random stale flow.fi 's/^    (\*g).condition = gen.KEEP$//' &
    mutant random token swsb.fi 's/if (\*b).writer\[k\] != NEVER .*$//' &
    mutant random payload swsb.fi 's/if writes { (\*n).read = .*$//' &
    mutant random distance swsb.fi 's/^const MAX_DISTANCE: u32 = 7/const MAX_DISTANCE: u32 = 9/' &
    mutant random coverage storage.fi 's/ || c == op.OP_STSHR//' &
    wait
    mutant random wide arith.fi 's/inst.SHL, high, high/inst.SHR, high, high/' &
    mutant stages overlap memory.fi 's/if v.nr == at.nr {/if false {/' &
    mutant stages facing pixel.fi 's/^const FRONT_G12: u32 = 4/const FRONT_G12: u32 = 0/' &
    mutant stages quads pixel.fi 's/0x11001010/0x11010010/' &
    mutant stages linear sample.fi 's/return place << gen.WITHOUT_PERSPECTIVE/return place/' &
    mutant samples quadshift sample.fi 's/^const QUAD_SHIFTS: u32 = 0x44440000/const QUAD_SHIFTS: u32 = 0/' &
    mutant samples sampleplace sample.fi 's/^const ACROSS: u32 = 0xA2E6/const ACROSS: u32 = 0xA26E/' &
    mutant samples centroid sample.fi 's/place = gen.CENTROID/place = gen.MIDDLE/' &
    mutant samples sampleword texture.fi 's/push(g, q, (\*r).reference, inst.F)/push(g, q, op.NONE, inst.F)/' &
    wait
    mutant primitives together held.fi 's/|| has(h, slot) { release/|| true { release/' &
    mutant primitives cutbits lower.fi 's/if cut_words(x) > 1 {/if false {/' &
    mutant patches idlelanes lower.fi 's/if guarded { prog.begin_if.*$/if guarded { prog.begin_if(p, prog.bconst(p, true)) }/' &
    mutant patches levels entry.fi 's/return 7 - k/return k/' &
    mutant primitives cornerhandle corners.fi 's/(\*x).cond = inst.C_Z/(*x).cond = inst.C_NZ/' &
    mutant primitives packedcorners geometry.fi 's/^.*(\*g).single = .*$//' &
    mutant primitives headerword entry.fi 's/^const VIEWPORT: u32 = 2/const VIEWPORT: u32 = 1/' &
    mutant patches meeting gateway.fi 's/^const COUNT_GEN12: u32 = 8/const COUNT_GEN12: u32 = 9/' &
    wait
    mutant stages group compute.fi 's/\[4, 24, 28\]/[4, 20, 24]/' &
    mutant stages entry vertex.fi 's/send_pair(g, 2 + (n as u32)/send_pair(g, 1 + (n as u32)/' &
    wait
    mutant random uniformword uniform.fi 's/^const COUNT_UP: u32 = 0x76543210/const COUNT_UP: u32 = 0x67543210/' &
    mutant random uniformwritten uniform.fi 's/prog.writes_buffers((\*g).p) || //' &
    mutant uniforms pushplace uniform.fi 's/reg = reg + p.blocks/reg = reg + 1/' &
    mutant random pushedinputs vertex.fi 's/let first: u32 = FIRST + .*$/let first: u32 = FIRST/' &
    mutant random pushedplanes pixel.fi 's/(\*o).payload + (\*o).pushed + (n as u32)/(*o).payload + (n as u32)/' &
    mutant random flatplace pixel.fi 's/(slot \& 1) \* 16 + 12/(slot \& 1) * 16 + 8/' &
    wait
    mutant random aimedearly aim.fi 's/v >= behind_messages(g) \&\& //' &
    mutant random aimedcast gen.fi 's/let u: u32 = alloc.unit_of((\*g).r, v)$/let u: u32 = v/' &
    mutant random plane pixel.fi 's/inst.PLN, d, across/inst.PLN, d, start/' &
    mutant random unsure lower.fi 's/(depth != 0 || returned)/returned/' &
    mutant random weights16 pixel.fi 's/weights + k \* 2 + 1/weights + 1/' &
    mutant random quads16 arith.fi 's/(\*x).first + quad \* 4/(*x).first + (quad % 2) * 4/' &
    mutant random span16 inst.fi 's/return (r.sub + (last + 1).*$/return 1/' &
    mutant random divide16 arith.fi 's/gen.eight(math(\(.*\)), k)$/math(\1)/' &
    mutant stages vertexentry ../gfx/draw/urb.fi 's/^    if fetch.elements(p) > results .*$//' &
    mutant tiles column ../gfx/tile.fi 's/^const COLUMN_BYTES: u64 = 512/const COLUMN_BYTES: u64 = 256/' &
    mutant tiles bitorder ../gfx/tile.fi 's/((y \& 56) << 3) | ((x \& 56) << 6)/((x \& 56) << 3) | ((y \& 56) << 6)/' &
    mutant random groupsize ../ir/regs/alloc.fi 's/if free == n { return r - n }/if free == 1 { return r - 1 }/' &
    mutant random groupplace texture.fi 's|inst.grf(gen.placed(g, home), inst.UD)|inst.grf(gen.placed(g, 0) + home, inst.UD)|' &
    mutant uniforms inverse arith.fi 's|1.0f / \*((&bits)|2.0f / *((\&bits)|' &
    mutant stages samplergroup texture.fi 's/^const GROUP_BYTES: u32 = 256/const GROUP_BYTES: u32 = 128/' &
    mutant stages leftout texture.fi 's/^const LEFT_OUT_SHIFT: u32 = 12/const LEFT_OUT_SHIFT: u32 = 24/' &
    mutant stages secondcolor pixel.fi 's/ahead + 4, slots.SECOND_COLOR/ahead + 4, 0/' &
    mutant stages headermask pixel.fi 's/if (\*(\*g).out).discards { gen.once.*$//' &
    mutant stages target9 pixel.fi 's/inst.imm(inst.UD, target)/inst.imm(inst.UD, 0)/' &
    mutant stages target12 pixel.fi 's/ex_desc = target \* INDEX_GEN12/ex_desc = 0/' &
    mutant stages place16 pixel.fi 's/QUADS + k \* 8/QUADS/' &
    wait
    mutant random sharedflag flow.fi 's/^        (\*g).condition = before$//' &
    mutant random halfjump flow.fi 's/(\*x).size = (\*g).whole \* 8/(*x).size = (*g).wide * 8/' &
    mutant random secondpayload pixel.fi 's/^    (\*g).apart = .*$/    (*g).apart = 0/' &
    mutant stages secondplaces pixel.fi 's/inst.scalar(PLACES + (\*g).half, QUADS/inst.scalar(PLACES, QUADS/' &
    mutant random secondpixels pixel.fi 's/inst.scalar(PLACES + (\*g).half, COVERAGE/inst.scalar(PLACES, COVERAGE/' &
    mutant random secondtarget pixel.fi 's/^const SECOND_HALF: u32 = 0x800/const SECOND_HALF: u32 = 0/' &
    mutant random secondseat gen.fi 's/^const SEATS_APART: u32 = 10/const SEATS_APART: u32 = 4/' &
    mutant random secondlanes gen.fi 's/(\*(\*g).l).first = half .*$/(*(*g).l).first = 0/' &
    wait
    mutant storage secondarray arrays.fi 's/ + (\*g).half \* (\*g).wide//' &
    mutant random sharedcast arith.fi 's/if from.file != inst.GRF || from.nr != ud.nr {/if from.file != inst.GRF {/' &
    mutant uniforms writeearly ../ir/regs/share.fi 's/if v != op.NONE \&\& alloc.unit_of(a, v) == u { return false }//' &
    mutant random writeflow ../ir/regs/share.fi 's/if op.is_flow(code) || /if /' &
    mutant widths always ../gfx/program.fi 's/(\*once).cycles \* 2.0f/(*once).cycles * 9.0f/' &
    mutant widths never ../gfx/program.fi 's/(\*once).cycles \* 2.0f/(*once).cycles/' &
    mutant random seatunfilled scratch.fi 's/if !(\*s).filled\[k\] {/if false {/' &
    mutant random seatforgets scratch.fi 's/if (\*s).changed\[k\] {/if false {/' &
    mutant random seatevery scratch.fi 's/^    (\*x).b_len = 1$/    (*x).b_len = 1; (*x).all_lanes = true/' &
    mutant storage texturekept texture.fi 's/{ gen.keep(.*$/{ }/' &
    mutant random arraybounds arrays.fi 's/where_index(g, i, inst.C_L, len)/where_index(g, i, inst.C_L, len + 1)/' &
    mutant random arraydirty arrays.fi 's/if !is_filled(g, a) { zero(g, a) }//' &
    mutant widths scattered ../ir/regs/alloc.fi 's/return ((\*a).m.regs - 1 - k) as usize/return k as usize/' &
    wait
} > "$T/mutants"
sort "$T/mutants"
grep -q FAIL "$T/mutants" && rc=1
exit $rc
