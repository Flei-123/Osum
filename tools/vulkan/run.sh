#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/vulkan/run.sh -- libvulkan.so.1 (Firn, lib/vulkan) against lavapipe: same C client, byte-identical readbacks, mutation counter-proofs.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
LVP=/usr/share/vulkan/icd.d/lvp_icd.x86_64.json
D=$(mktemp -d); trap 'rm -rf "$D"' EXIT
. tools/lib/tmpdir.sh; osum_tmp_guard "${1:-}" "$D"
pass=0; fail=0
ck() { if [ "$2" = ok ]; then pass=$((pass+1)); echo "  ok   $1"; else fail=$((fail+1)); echo "  FAIL $1"; fi; }
python3 -I tools/vulkan/genproc.py "$PWD" > /dev/null
git diff --quiet -- lib/vulkan/vkproc.fi lib/vulkan/vkextlist.fi && ck "vkproc.fi is generated from the exports (no drift)" ok || ck "vkproc.fi is generated from the exports (no drift)" no
gcc -O1 -Wall -o "$D/client" tools/vulkan/client.c -ldl && ck "client builds" ok || { ck "client builds" no; exit 1; }
FIRNLIB="$PWD/lib" $FIRNC --shared -o "$D/libvulkan.so.1" lib/vulkan/libvulkan.fi > "$D/build.log" 2>&1 && ck "firnc --shared builds libvulkan.so.1" ok || { ck "firnc --shared builds libvulkan.so.1" no; grep -v '^warning' "$D/build.log" | head -20; exit 1; }
n=$(nm -D "$D/libvulkan.so.1" | grep -c ' T vk')
[ "$n" -ge 80 ] && ck "at least 80 vk* symbols exported ($n)" ok || ck "at least 80 vk* symbols exported ($n)" no
VK_DRIVER_FILES=$LVP "$D/client" libvulkan.so.1 1 > "$D/lvp.txt" 2>&1
grep -q "^VK DONE bad=0" "$D/lvp.txt" && ck "reference lavapipe: client passes" ok || ck "reference lavapipe: client passes" no
stdbuf -o0 "$D/client" "$D/libvulkan.so.1" > "$D/ours.txt" 2>&1
grep -q "^VK DONE bad=0" "$D/ours.txt" && ck "OrientOS ICD: client passes" ok || { ck "OrientOS ICD: client passes" no; grep FAIL "$D/ours.txt" | head; }
grep -q "^VK info device=Nunatak" "$D/ours.txt" && ck "the driver reports its name" ok || ck "the driver reports its name" no
c=$(grep -c "^VK ok" "$D/ours.txt"); [ "$c" -ge 25 ] && ck "at least 25 client checks ok ($c)" ok || ck "at least 25 client checks ok ($c)" no
grep "^VK case" "$D/lvp.txt" > "$D/lvp.cases"; grep "^VK case" "$D/ours.txt" > "$D/ours.cases"
[ "$(wc -l < "$D/ours.cases")" -ge 5 ] && cmp -s "$D/lvp.cases" "$D/ours.cases" && ck "readback hashes == lavapipe (5 cases, byte identical)" ok || { ck "readback hashes == lavapipe (5 cases, byte identical)" no; diff "$D/lvp.cases" "$D/ours.cases" | head -6; }
OSUM_VULKAN=cpu "$D/client" "$D/libvulkan.so.1" > "$D/cpu.txt" 2>&1
grep "^VK case" "$D/cpu.txt" | cmp -s - "$D/lvp.cases" && ck "OSUM_VULKAN=cpu draws the same pictures" ok || ck "OSUM_VULKAN=cpu draws the same pictures" no
mutate() {
    local name=$1 file=$2 expr=$3
    rm -rf "$D/m"; mkdir -p "$D/m"; cp -r lib "$D/m/lib"
    sed -i "$expr" "$D/m/lib/vulkan/$file"
    if cmp -s "lib/vulkan/$file" "$D/m/lib/vulkan/$file"; then ck "counter-proof $name: mutation applied" no; return; fi
    FIRNLIB="$D/m/lib" $FIRNC --shared -o "$D/m/libvulkan.so.1" "$D/m/lib/vulkan/libvulkan.fi" > "$D/m/build.log" 2>&1 || { ck "counter-proof $name: mutant builds" no; return; }
    timeout 60 stdbuf -o0 "$D/client" "$D/m/libvulkan.so.1" > "$D/m/out.txt" 2>&1
    grep "^VK case" "$D/m/out.txt" > "$D/m/cases"
    cmp -s "$D/lvp.cases" "$D/m/cases" && ck "counter-proof $name: mutant must differ from lavapipe" no || ck "counter-proof $name: mutant differs from lavapipe" ok
}
mutate "no BGRA swizzle" ../gpu/pixel/format.fi 's/if family == 5 { return blue_first(\(.*\)) }$/if family == 5 { return \1 }/'
mutate "ignored row length" vkimagecopy.fi 's/var across: u32 = rt.ld32(g, 2)/var across: u32 = 0/'
mutate "wrong copy offset" vkexec.fi 's/rt.mem_copy(dp + d_o, sp + so, n as usize)/rt.mem_copy(dp + d_o, sp, n as usize)/'
mutate "fill skipped" vkexec.fi 's/if op == vkcmd.OP_FILL { exec_fill(rec) }//'
gcc -O1 -Wall -o "$D/draw" tools/vulkan/draw.c -ldl && ck "draw client builds" ok || { ck "draw client builds" no; exit 1; }
mkdir -p "$D/lvpd" "$D/oursd"
bash tools/vulkan/shaders.sh "$D/spv" && ck "shaders compile" ok || { ck "shaders compile" no; exit 1; }
WSI_CASES="wsi wsi1 wsi2"
VK_DRIVER_FILES=$LVP timeout 120 "$D/draw" libvulkan.so.1 1 "$D/lvpd" "$D/spv" > "$D/draw_lvp.txt" 2>&1
grep -q "^VK DONE bad=0" "$D/draw_lvp.txt" && ck "draw client: lavapipe reference passes" ok || ck "draw client: lavapipe reference passes" no
CASES=$(cd "$D/lvpd" && ls *.rgba | sed 's/\.rgba$//') # every picture of the client, none can be forgotten
n=$(wc -w <<< "$CASES")
[ "$n" -ge 90 ] && ck "lavapipe drew $n pictures" ok || ck "lavapipe drew $n pictures, 90 or more expected" no
timeout 120 stdbuf -o0 "$D/draw" "$D/libvulkan.so.1" 0 "$D/oursd" "$D/spv" > "$D/draw_ours.txt" 2>&1
grep -q "^VK DONE bad=0" "$D/draw_ours.txt" && ck "draw client: OrientOS ICD passes" ok || { ck "draw client: OrientOS ICD passes" no; grep FAIL "$D/draw_ours.txt" | head; }
if [ ! -e /dev/dri/renderD128 ]; then # with a GPU this would be allowed to draw
    mkdir -p "$D/gpud"
    OSUM_VULKAN=gpu timeout 120 "$D/draw" "$D/libvulkan.so.1" 0 "$D/gpud" "$D/spv" > "$D/draw_gpu.txt" 2>&1
    grep -q "^VK FAIL draw tri submits" "$D/draw_gpu.txt" && ck "OSUM_VULKAN=gpu without a GPU loses the device" ok || ck "OSUM_VULKAN=gpu without a GPU loses the device" no
fi
draw_match() {
    local dir=$1 c r=0
    for c in $CASES; do
        python3 -I tools/vulkan/cmp.py "$D/lvpd/$c.rgba" "$dir/$c.rgba" 0.5 4 > "$dir/$c.cmp" 2>&1 || r=1
    done
    return $r
}
for c in $CASES; do
    python3 -I tools/vulkan/cmp.py "$D/lvpd/$c.rgba" "$D/oursd/$c.rgba" 0.5 4 > "$D/oursd/$c.cmp" 2>&1 && ck "draw $c == lavapipe ($(cat "$D/oursd/$c.cmp"))" ok || ck "draw $c == lavapipe ($(cat "$D/oursd/$c.cmp"))" no
done
for c in $WSI_CASES; do
    python3 -I tools/vulkan/cmp.py "$D/lvpd/fui.rgba" "$D/oursd/$c.rgba" 0.5 4 > "$D/oursd/$c.cmp" 2>&1 && ck "swapchain frame $c == lavapipe fui ($(cat "$D/oursd/$c.cmp"))" ok || ck "swapchain frame $c == lavapipe fui ($(cat "$D/oursd/$c.cmp"))" no
done
[ "$(grep -c '^VK ok sink rows' "$D/draw_ours.txt")" -eq 3 ] && ck "present sink rows == swapchain readback (3 frames, strided)" ok || ck "present sink rows == swapchain readback (3 frames, strided)" no
[ "$(grep -c '^VK ok acquire cycles' "$D/draw_ours.txt")" -eq 1 ] && [ "$(grep -c '^VK ok present counter' "$D/draw_ours.txt")" -eq 1 ] && ck "acquire cycles 3 images, present counter 3" ok || ck "acquire cycles 3 images, present counter 3" no
[ "$(grep '^VK img wsi' "$D/draw_ours.txt" | awk '{print $4}' | sort -u | wc -l)" -eq 1 ] && ck "3 swapchain images render identical pixels" ok || ck "3 swapchain images render identical pixels" no
[ "$(grep '^VK img wsi$\|^VK img wsi ' "$D/draw_ours.txt" | awk '{print $4}')" = "$(grep '^VK img fui ' "$D/draw_ours.txt" | awk '{print $4}')" ] && ck "swapchain frame hash == offscreen fui hash (byte identical)" ok || ck "swapchain frame hash == offscreen fui hash (byte identical)" no
grep '^VK time wsi_frame_ms' "$D/draw_ours.txt"
# The number of threads, the size of the tiles and the programs for covered blocks must not change a pixel.
same_pictures() { # <name> <library> <threads>
    local out="$D/same" c r=ok
    rm -rf "$out"; mkdir -p "$out"
    OSUM_VULKAN_THREADS=$3 timeout 120 "$D/draw" "$2" 0 "$out" "$D/spv" > "$D/same.txt" 2>&1
    for c in $CASES; do cmp -s "$D/oursd/$c.rgba" "$out/$c.rgba" || { r=no; echo "       $c differs"; }; done
    ck "$1" $r
}
same_pictures "one thread draws the same pictures" "$D/libvulkan.so.1" 1
cp -r lib "$D/eager"
sed -i 's/^const TILE_W: i64 = .*/const TILE_W: i64 = 16/; s/^const TILE_H: i64 = .*/const TILE_H: i64 = 8/' "$D/eager/gpu/cpu/bins.fi"
sed -i 's/^const WORTH_A_RUN: i64 = .*/const WORTH_A_RUN: i64 = 4/' "$D/eager/gpu/cpu/paint.fi"
sed -i 's/^const WORTH_BUILDING: u64 = .*/const WORTH_BUILDING: u64 = 0/' "$D/eager/vulkan/vkvariant.fi"
[ "$(diff -r lib "$D/eager" | grep -c '^>')" -eq 4 ] && ck "tiny tiles: constants found" ok || ck "tiny tiles: constants found" no
FIRNLIB="$D/eager" $FIRNC --shared -o "$D/eager.so" "$D/eager/vulkan/libvulkan.fi" > "$D/build.log" 2>&1
same_pictures "tiny tiles and programs for covered blocks draw the same pictures" "$D/eager.so" 8
mutate_wsi() {
    local name=$1 file=$2 expr=$3 pat=$4
    rm -rf "$D/m"; mkdir -p "$D/m/out"; cp -r lib "$D/m/lib"
    sed -i "$expr" "$D/m/lib/vulkan/$file"
    if cmp -s "lib/vulkan/$file" "$D/m/lib/vulkan/$file"; then ck "wsi counter-proof $name: mutation applied" no; return; fi
    FIRNLIB="$D/m/lib" $FIRNC --shared -o "$D/m/libvulkan.so.1" "$D/m/lib/vulkan/libvulkan.fi" > "$D/m/build.log" 2>&1 || { ck "wsi counter-proof $name: mutant builds" no; return; }
    timeout 120 stdbuf -o0 "$D/draw" "$D/m/libvulkan.so.1" 0 "$D/m/out" "$D/spv" > "$D/m/out.txt" 2>&1
    if grep -q "^VK FAIL $pat" "$D/m/out.txt"; then ck "wsi counter-proof $name: client reports FAIL $pat" ok; else ck "wsi counter-proof $name: mutant must fail $pat" no; fi
}
mutate_wsi "sink stride ignored" vkwsi.fi 's/&whole, dst, stride, false/\&whole, dst, w * 4, false/' "sink rows"
mutate_wsi "present skips sink" vkwsi.fi 's/if dst == 0 as u64 { return }/return/' "sink rows"
mutate_wsi "acquire does not advance" vkwsi.fi 's/(i + 1 as u64) % n)/i)/' "acquire cycles"
mutate_wsi "present counter dropped" vkwsi.fi 's/S_PRESENTS) + 1 as u64)/S_PRESENTS))/' "present counter"
# Mutants of the renderer run side by side; each writes one line, counted at the end. MUTANTS=<pattern> only runs those whose name matches.
MUTANTS=${MUTANTS:-.}
MUTANT_JOBS=8
mutant_verdict() { # <name> <dir> <file below lib> <sed expression>
    local name=$1 d=$2 file=$3
    mkdir -p "$d/out"; cp -r lib "$d/lib"
    sed -i "$4" "$d/lib/$file"
    if cmp -s "lib/$file" "$d/lib/$file"; then echo "no draw counter-proof $name: mutation applied"; return; fi
    FIRNLIB="$d/lib" $FIRNC --shared -o "$d/libvulkan.so.1" "$d/lib/vulkan/libvulkan.fi" > "$d/build.log" 2>&1 || { echo "no draw counter-proof $name: mutant builds"; return; }
    timeout 120 stdbuf -o0 "$D/draw" "$d/libvulkan.so.1" 0 "$d/out" "$D/spv" > "$d/out.txt" 2>&1
    if draw_match "$d/out"; then echo "no draw counter-proof $name: mutant must differ from lavapipe"; else echo "ok draw counter-proof $name: mutant differs from lavapipe"; fi
}
mutants=0
mutate_draw() { # <name> <file below lib> <sed expression>
    [[ $1 =~ $MUTANTS ]] || return 0
    mutants=$((mutants+1))
    local d="$D/mutant$mutants"
    while [ "$(jobs -rp | wc -l)" -ge "$MUTANT_JOBS" ]; do wait -n; done
    { mutant_verdict "$1" "$d" "$2" "$3" > "$D/verdict$mutants"; rm -rf "$d"; } &
}
mutate_draw "render pass load op dropped" vulkan/vksubpass.fi 's/ == vkattach.LOAD_CLEAR { clear = / == 99 { clear = /'
mutate_draw "first workgroup ignored" vulkan/vkdispatch.fi 's/ +% (\*d).first\[1\]//'
mutate_draw "format of a buffer view ignored" vulkan/vktexel.fi 's/t.format = number_of(view)/t.format = 100/'
mutate_draw "offset of a buffer view ignored" vulkan/vktexel.fi 's/vkobj.obj_get(view, vkobj.K_BVIEW, OFFSET)/0/'
mutate_draw "specialization constants ignored" spirv/ir/specialize.fi 's/if number == 0 || .*/if true { return usual }/'
mutate_draw "clear attachments ignored" vulkan/vkrender.fi 's/if op == vkcmd.OP_CLEAR_ATT .*//'
mutate_draw "blit flip ignored" vulkan/vkblit.fi 's/if dst.to < dst.from { at = 1.0f - at }//'
mutate_draw "viewport y flipped" gpu/cpu/setup.fi 's/((\*p).y \* back + 1.0)/(1.0 - (*p).y * back)/'
mutate_draw "push constants dropped" vulkan/vkrender.fi 's/if op == vkcmd.OP_PUSH .*//'
mutate_draw "blend ignored" vulkan/vkpipe.fi 's/on: rt.ld32(at, 0) != 0/on: false/'
mutate_draw "depth test ignored" vulkan/vkpipe.fi 's/(\*s).depth = .*/(*s).depth = false/'
mutate_draw "depth write ignored" vulkan/vkpipe.fi 's/(\*s).depth_write = .*/(*s).depth_write = true/'
mutate_draw "depth compare op ignored" vulkan/vkpipe.fi 's/(\*s).depth_compare = .*/(*s).depth_compare = 1/'
mutate_draw "stencil ignored" vulkan/vkpipe.fi 's/(\*s).stencil = .*/(*s).stencil = false/'
mutate_draw "alpha blend factors swapped" vulkan/vkpipe.fi 's/src_alpha: rt.ld32(at, 4), dst_alpha: rt.ld32(at, 5)/src_alpha: rt.ld32(at, 5), dst_alpha: rt.ld32(at, 4)/'
mutate_draw "back of the stencil ignored" vulkan/vkpipe.fi 's/read_face(ds + 68)/read_face(ds + 40)/'
mutate_draw "cull ignored" vulkan/vkpipe.fi 's/vkstate.cull_mode(&(\*p).fixed.cull, .*//'
mutate_draw "front face ignored" vulkan/vkpipe.fi 's/cull.clockwise = rt.ld32(raster + 36, 0) == 1/cull.clockwise = false/'
mutate_draw "command buffer capped at 2048 commands" vulkan/vkcmd.fi 's/const CMD_LIMIT: usize = 1048576/const CMD_LIMIT: usize = 2048/'
mutate_draw "colors cut instead of rounded" gpu/pixel/pack.fi 's/prog.un(p, op.OP_FRINT, \(prog.bin(p, op.OP_FMUL, cut, prog.fconst(p, scale))\))/\1/'
mutate_draw "order of the colors ignored" gpu/pixel/format.fi 's/if family == 5 { return blue_first(\(.*\)) }$/if family == 5 { return \1 }/'
mutate_draw "index buffer offset ignored" vulkan/vkvertex.fi 's/r.base = r.base + offset/r.base = r.base/'
mutate_draw "vertex attribute offset ignored" vulkan/vkvertex.fi 's/ + ((\*a).offset as u64)$//'
mutate_draw "texture slot shifted" vulkan/vkbind.fi 's/put_buffer(b, (\*u).image\[k\], /put_buffer(b, (*u).image[k] + 1, /'
mutate_draw "scissor ignored" vulkan/vkrender.fi 's/if !(\*s).has_scissor { return r }/if true { return r }/'
mutate_draw "draws share what a command changed" vulkan/vkrender.fi 's/if !is_watched(op, rec) { (\*s).settled = false }//'
mutate_draw "draws share the state of another pipeline" vulkan/vkrender.fi '/^fn bind_pipeline/,/^}/ s/^    (\*s).settled = false$//'
mutate_draw "viewport ignored" vulkan/vkrender.fi 's/if !(\*s).has_viewport {/if true {/'
mutate_draw "sides of the viewport do not cut" vulkan/vkrender.fi 's/raster.common(&(\*s).attachments.area, &sides)/(*s).attachments.area/'
mutate_draw "uniform buffer offset ignored" vulkan/vkdesc.fi 's|part(&(\*k).all, rt.ld64(info, 1), WHOLE)|part(\&(*k).all, 0, WHOLE)|'
mutate_draw "dynamic uniform offset ignored" vulkan/vkbind.fi 's/let offset: u64 = (\*b).offset\[slot\]/let offset: u64 = 0/'
mutate_draw "render area ignored" vulkan/vkattach.fi 's/(\*a).area = raster.common(\&(\*a).area, \&all)/(*a).area = all/'
mutate_draw "first instance ignored" vulkan/vkscene.fi 's/((\*p).instance + i) as u32/i as u32/'
mutate_draw "instance rate ignored" vulkan/vkvertex.fi 's/if !(\*v).per_instance {/if true {/'
mutate_draw "repeat wrap ignored" gpu/cpu/texture/axis.fi 's/{ return prog.bin(p, op.OP_FSUB, t, prog.un(p, op.OP_FFLOOR, t)) }/{ return t }/;s/if wrap != state.WRAP_REPEAT { return clamped/if wrap != 99 { return clamped/'
mutate_draw "texel centre ignored" gpu/cpu/texture/axis.fi 's/if (\*q).linear { x = .*//'
mutate_draw "flat varyings interpolated" gpu/cpu/setup.fi 's/if (\*l).mode\[k\] == link.FLAT/if (*l).mode[k] == 99/'
mutate_draw "state set by commands ignored" vulkan/vkstate.fi 's/if open == 0 { return }/if true { return }/'
mutate_draw "stride set by a command ignored" vulkan/vkstate.fi 's/if is_open(open, STRIDE) .*//'
mutate_draw "stencil commands mix up the sides" vulkan/vkstate.fi 's/if faces & FACE_BACK != 0/if faces \& FACE_FRONT != 0/'
mutate_draw "constant depth bias ignored" gpu/cpu/setup.fi 's/(\*b).constant as f64 \* step/0.0/'
mutate_draw "depth bias by slope ignored" gpu/cpu/setup.fi 's/ + (\*b).slope as f64 .*//'
mutate_draw "end of a strip ignored" vulkan/vkassembly.fi 's/if !restart || /if true || /'
mutate_draw "points are lost" gpu/cpu/primitives.fi 's/if !clip.in_depth(&middle, .*/return/'
mutate_draw "lines lose their direction" gpu/cpu/primitives.fi 's/if math.fabs(across) >= math.fabs(down)/if true/'
mutate_draw "secondary command buffers skipped" vulkan/vkexec.fi 's/{ exec_list(rt.ld64(rec, 1), rs) }/{ }/'
mutate_draw "count of indirect draws ignored" vulkan/vkindirect.fi 's/if said < r.count/if false/'
mutate_draw "copies between images lose their place" vulkan/vkimagecopy.fi 's/pair(rt.ld32(g, 11) \/ across_to, rt.ld32(g, 12) \/ across_to)/0/'
mutate_draw "level of a target ignored" vulkan/vkattach.fi 's/(\*v).level, (\*v).slice + sample)/0, (*v).slice + sample)/'
mutate_draw "layer of a target ignored" vulkan/vkattach.fi 's/(\*v).level, (\*v).slice + sample)/(*v).level, sample)/'
mutate_draw "second target is lost" vulkan/vkattach.fi 's/while k < state.MAX_OUTPUTS {/while k < 1 {/'
mutate_draw "comparison of a sampler ignored" gpu/cpu/texture/texel.fi 's/if (\*c).reference != op.NONE { v.c.*//'
mutate_draw "corners of a cube not found" gpu/cpu/texture/cube.fi 's/let turned_s: u32 = .*/let turned_s: u32 = s/'
mutate_draw "element of a buffer array ignored" spirv/ir/mem.fi 's/(\*r).element = inside(m, t, parse.const_word(m, known))/(*r).element = 0/'
mutate_draw "slots of a layout ignored" spirv/ir/translate.fi 's/f.slots = slots//'
mutate_draw "offset in an update template ignored" vulkan/vktemplate.fi 's/at: rt.ld64(e, 2) + /at: /'
mutate_draw "a pushed descriptor drops the others" vulkan/vkbind.fi 's/if (\*b).block\[number\] != own || (\*b).own_set != number {/if true {/'
mutate_draw "pushing drops a bound set" vulkan/vkbind.fi 's/if (\*b).block\[(\*b).own_set\] == own { \(.*\) }/\1/'
mutate_draw "pushed texture loses the sampler of its layout" vulkan/vkpush.fi 's/rt.st64(d, 2, sampler)/rt.st64(d, 2, 0)/'
mutate_draw "second color is the first one" gpu/cpu/linkcolors.fi 's/color_from(k, linkstate.OUT_SECOND)/color_from(k, 0)/'
mutate_draw "sample mask ignored" spirv/ir/mem.fi 's/    prog.ctl(p, op.OP_KILL)$//'
mutate_draw "depth is not clamped" gpu/cpu/linktests.fi 's/if may_leave { z = clamped(k, exact) }//'
mutate_draw "cut off instead of clamped" gpu/cpu/clip.fi 's/if unclipped { return SIDES }//; s/|| !unclipped \&\& !(/|| !(/'
mutate_draw "computed number of a texture ignored" spirv/ir/handle.fi 's/fixed((\*h).image + k \*/fixed((*h).image + 0 */'
mutate_draw "barriers do not wait" spirv/ir/atomic.fi 's/== SCOPE_WORKGROUP {/== 99 {/'
mutate_draw "atomics on images add nothing" gpu/cpu/texture/write.fi 's/prog.un(p, op.OP_BITI, value), old)/prog.iconst(p, 0), old)/'
mutate_draw "writes past the edge of an image" gpu/cpu/texture/write.fi 's/prog.begin_if(p, s.inside)/prog.begin_if(p, prog.bconst(p, true))/'
mutate_draw "shared memory is one word" spirv/ir/mem.fi 's/state.tab((\*f).base, (\*r).root) + (\*r).leaf + c)$/0)/'
mutate_draw "all samples in the middle" gpu/cpu/setup.fi 's/places.across(k) as i64/0/; s/places.down(k) as i64/0/'
mutate_draw "depth of the middle for every sample" gpu/cpu/setup.fi 's/depth + step_to(&(\*v).spots.sample\[k\], own\[1\], own\[2\])/depth/'
mutate_draw "samples are not mixed" vulkan/vkresolve.fi 's/samples: vkimage.samples((\*w).src)/samples: 1/'
mutate_draw "sample mask of a pipeline ignored" vulkan/vkpipe.fi 's/if rt.ld64(ms, 4) != 0 .*//'
mutate_draw "samples a shader chose are ignored" gpu/cpu/setup.fi 's/(1 as u32) << (\*v).spots.only/1/'
mutate_draw "depth of a sample rounded in another way" gpu/cpu/link.fi 's/return linkstate.plane_from(k, words.T_DEPTH + (\*k).sample, words.T_Z)/return prog.bin((*k).p, op.OP_FMUL, linkstate.plane_from(k, words.T_DEPTH + (*k).sample, words.T_Z), prog.fconst((*k).p, 1.0000001f))/'
mutate_draw "alpha covers everything" vulkan/vkpipe.fi 's/alpha_covers = rt.ld32(ms, 10) != 0/alpha_covers = false/'
mutate_draw "number of a sample ignored" gpu/cpu/texture/lower.fi 's/var layer: u32 = (\*c).lod/var layer: u32 = prog.fconst(p, 0.0f)/'
mutate_draw "clears are lost" gpu/cpu/scene.fi 's/^        fill.paint(.*$//'
mutate_draw "helper pixels skipped" gpu/cpu/link.fi 's/if quads { running = linktests.whole_quads(p, running) }//'
wait
for i in $(seq "$mutants"); do
    if read -r verdict text < "$D/verdict$i"; then ck "$text" "$verdict"; else ck "draw counter-proof $i: no verdict" no; fi
done
echo "VULKAN: $pass ok, $fail failed"
[ "$fail" -eq 0 ]
