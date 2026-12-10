#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/qemu.sh >/dev/null 2>&1
. tools/lib/summary.sh
summary_begin GPUCOMP
T=$(mktemp -d)
XPID=""
cleanup() { [ -n "$XPID" ] && kill "$XPID" 2>/dev/null; rm -rf "$T"; }
trap 'cleanup; summary_guard' EXIT
K=${GPUCOMP_KERNEL:-$T/k.mb}
if [ -z "${GPUCOMP_KERNEL:-}" ]; then
    bash tools/build-kernel.sh "$K" >"$T/build.log" 2>&1 || { echo "build failed"; tail -20 "$T/build.log"; exit 1; }
fi
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }

Xvfb -displayfd 3 -screen 0 800x600x24 -nolisten tcp 3>"$T/xdisplay" >/dev/null 2>&1 &
XPID=$!
i=0
while [ ! -s "$T/xdisplay" ] && [ $i -lt 50 ]; do sleep 0.1; i=$((i+1)); done
XD=":$(head -n1 "$T/xdisplay")"
[ "$XD" = ":" ] && { bad "Xvfb did not start"; summary_emit "$pass" "$fail" 1; exit 1; }

run_case() {
    local tag=$1 words=$2 device=$3 display=$4 stop=$5
    local out=$T/$tag.txt
    DISPLAY=$XD timeout 150 $QEMU_X86 -kernel "$K" -m 256 \
        -append "gfx disp nocursor fbtest fbhold $words nokbd nosched noproc nofs" \
        -serial "file:$out" -display "$display" -no-reboot \
        -trace enable=virtio_gpu_cmd_set_scanout -trace enable=virtio_gpu_cmd_res_flush -D "$T/$tag.trace" \
        -vga std -device "$device" \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 >"$T/$tag.qemu" 2>&1 &
    local pid=$!
    local n=0
    while [ $n -lt 700 ]; do
        grep -aqE "$stop" "$out" 2>/dev/null && break
        kill -0 $pid 2>/dev/null || break
        sleep 0.2; n=$((n+1))
    done
    sleep 1
    kill $pid 2>/dev/null; wait $pid 2>/dev/null
}
field() { grep -a "^vgpu3d: wm $2" "$T/$1.txt" | head -n1 | sed -n "s/^vgpu3d: wm $2\([0-9]*\).*/\1/p"; }
has() { grep -aq "^vgpu3d: wm $2" "$T/$1.txt"; }
STOP="^vgpu3d: wm (end|no gl|no mem)"

echo "== GPU compositor core: 5 windows of odd sizes (one off-screen, one moving through the left edge), 800x600 target, textured quads vs CPU row copies"
run_case gl "wmdgpu wmdgpuprobe" "virtio-gpu-gl-pci" "gtk,gl=on" "$STOP"
SET=$(field gl "setup="); LAY=$(field gl "layers="); UPL=$(field gl "uploads=")
echo "   setup=${SET:-?} layers=${LAY:-?} uploads=${UPL:-?}"
[ "${SET:-x}" = "0" ] && ok "context, target, vertex buffer, states and shaders accepted by the host (setup 0)" || bad "setup failed at stage ${SET:-none}"
[ "${LAY:-0}" = "5" ] && [ "${UPL:-0}" = "5" ] && ok "5 window layers created and uploaded" || bad "layers=${LAY:-?} uploads=${UPL:-?}"
FB=$(field gl "first bad="); RD=$(field gl "read=")
[ -z "${RD:-}" ] && ok "TRANSFER_FROM_HOST_3D read the composed target back" || bad "readback failed"
echo "   first frame: pixels differing from the CPU reference = ${FB:-?}"
[ "${FB:-x}" = "0" ] && ok "first full composition equals the CPU reference exactly (480000 pixels)" || bad "first composition differs (bad=${FB:-none})"
LB=$(field gl "last bad="); LM=$(field gl "last max=")
echo "   after 24 moving frames: bad=${LB:-?} max channel diff=${LM:-?}"
[ "${LB:-x}" = "0" ] && ok "after 24 frames of a window moving through the screen edge the picture equals the CPU reference exactly" || bad "last frame differs (bad=${LB:-none})"
[ "${LM:-x}" = "0" ] && ok "largest channel difference is 0 (opaque copy is bit exact)" || bad "channel difference ${LM:-none}"
FR=$(field gl "frames=")
[ "${FR:-0}" = "24" ] && ok "24 frames composed and synced on the host" || bad "frames=${FR:-?}"
CPU=$(field gl "cpu cyc="); BLD=$(field gl "build cyc="); SUB=$(field gl "submit cyc="); SYN=$(field gl "synced cyc=")
echo "   cycles per frame: cpu compose=${CPU:-?}  gpu build=${BLD:-?}  gpu submit=${SUB:-?}  gpu synced=${SYN:-?}"
[ "${CPU:-0}" -gt 0 ] && [ "${BLD:-0}" -gt 0 ] && [ $(( ${BLD:-1} * 10 )) -lt "${CPU:-0}" ] && ok "guest CPU cost of building a GPU frame is below 1/10 of the CPU composition (offload)" || bad "no guest CPU offload (cpu=${CPU:-?} build=${BLD:-?})"
[ "${SYN:-0}" -gt 0 ] && [ "${SYN:-0}" -lt $(( ${CPU:-0} * 20 )) ] 2>/dev/null && ok "wall time of a synced GPU frame ${SYN} cycles (host GL is software llvmpipe here, CPU composition ${CPU}) is sane" || bad "synced GPU frame implausible (synced=${SYN:-?} cpu=${CPU:-?})"
DB=$(field gl "dmg bad="); RB=$(field gl "dmg rect bytes="); FBY=$(field gl "dmg full bytes="); RC=$(field gl "dmg rect cyc="); FC=$(field gl "dmg full cyc=")
echo "   damage upload: bad=${DB:-?} bytes rect=${RB:-?} full=${FBY:-?} cycles rect=${RC:-?} full=${FC:-?}"
[ "${DB:-x}" = "0" ] && ok "two repainted odd-sized rectangles uploaded as boxes (offset + stride) equal the CPU reference exactly" || bad "partial upload differs (bad=${DB:-none})"
[ "${RB:-0}" -gt 0 ] && [ $(( ${RB:-0} * 10 )) -lt "${FBY:-0}" ] && ok "only ${RB} of ${FBY} bytes were uploaded (below 1/10 of the two full layers)" || bad "uploaded bytes not below 1/10 (${RB:-?} of ${FBY:-?})"
[ "${RC:-0}" -gt 0 ] && [ "${RC:-0}" -lt "${FC:-0}" ] && ok "the two box uploads cost ${RC} cycles, the two full layer uploads ${FC}" || bad "box upload not cheaper (${RC:-?} vs ${FC:-?})"
AB=$(field gl "alpha bad="); AM=$(field gl "alpha max="); AO=$(field gl "alpha off bad=")
echo "   alpha layer (ramp 0..254 over 120000 pixels): bad=${AB:-?} max channel diff=${AM:-?} copy-blend control bad=${AO:-?}"
[ "${AB:-x}" = "0" ] && [ "${AM:-9}" -le 2 ] && ok "a layer with per-pixel alpha drawn with the alpha blend state equals the CPU blend within 2 per channel" || bad "alpha blend differs (bad=${AB:-none} max=${AM:-none})"
[ "${AO:-0}" -ge 50000 ] 2>/dev/null && ok "control: the same layer drawn with the copy state leaves ${AO} pixels wrong" || bad "control: alpha flag not needed? (${AO:-none})"

CB=$(field gl "clip bad="); CP=$(field gl "clip px="); CF=$(field gl "clip full px="); CC=$(field gl "clip synced cyc="); CFC=$(field gl "clip full synced cyc="); CFR=$(field gl "clip frames="); CFB=$(field gl "clip fallback=")
echo "   damage-limited compose: bad=${CB:-?} pixels box=${CP:-?} full=${CF:-?} synced cycles box=${CC:-?} full=${CFC:-?} box frames=${CFR:-?} fallbacks=${CFB:-?}"
[ "${CB:-x}" = "0" ] && ok "composing only the two repainted rectangles equals the CPU reference of the whole frame exactly" || bad "box compose differs (bad=${CB:-none})"
[ "${CP:-0}" -gt 0 ] && [ $(( ${CP:-0} * 20 )) -lt "${CF:-0}" ] && ok "only ${CP} pixels were composed instead of ${CF} (below 1/20)" || bad "composed pixels not below 1/20 (${CP:-?} of ${CF:-?})"
[ "${CC:-0}" -gt 0 ] && [ "${CC:-0}" -lt "${CFC:-0}" ] && ok "the two box frames finished on the host in ${CC} cycles, the full frame in ${CFC}" || bad "box frames not faster (${CC:-?} vs ${CFC:-?})"
[ "${CFR:-0}" = "2" ] && ok "two box frames composed without a clear (an opaque layer covers each box)" || bad "box frames=${CFR:-?}"
[ "${CFB:-x}" = "1" ] && ok "a box that no opaque layer covers falls back to the full composition (1 fallback)" || bad "fallbacks=${CFB:-?}"

PO=$(field gl "present ok="); PB=$(field gl "present bad="); PC=$(field gl "present cyc="); PS=$(field gl "present sync cyc="); PN=$(field gl "present flushes=")
echo "   present through the scan-out: accepted=${PO:-?} bad=${PB:-?} cycles per box frame presented=${PC:-?} synced by readback=${PS:-?} flushes=${PN:-?}"
[ "${PO:-x}" = "1" ] && ok "SET_SCANOUT of the 3D target and RESOURCE_FLUSH are accepted by the host" || bad "present refused (ok=${PO:-none})"
[ "${PB:-x}" = "0" ] && ok "after presenting, the target still equals the CPU reference exactly" || bad "target differs after present (bad=${PB:-none})"
[ "${PC:-0}" -gt 0 ] && [ "${PS:-0}" -gt 0 ] && [ "${PN:-0}" -ge 9 ] && ok "a box frame presented through the scan-out takes ${PC} cycles, the same frame completed by readback sync ${PS}" || bad "present timing missing (${PC:-?} / ${PS:-?} / flushes ${PN:-?})"

SC=$(grep -a -c "virtio_gpu_cmd_set_scanout id 0, res 0x50, w 800, h 600" "$T/gl.trace" 2>/dev/null); FL=$(grep -a -c "virtio_gpu_cmd_res_flush res 0x50, w 800, h 600" "$T/gl.trace" 2>/dev/null)
echo "   host trace: scan-out binds of the target=${SC:-?} flushes of the target=${FL:-?}"
[ "${SC:-0}" -ge 1 ] && ok "host trace: SET_SCANOUT bound resource 0x50 (the 3D target, 800x600) to scan-out 0" || bad "host never bound the target as scan-out (binds=${SC:-?})"
[ "${FL:-x}" = "${PN:-y}" ] && ok "host trace: ${FL} RESOURCE_FLUSH of the target equal the ${PN} presents counted by the guest" || bad "host flushes ${FL:-?} differ from guest presents ${PN:-?}"

echo "== control wmdgpunoup: layer 2 never uploaded -> the equality check must FAIL"
run_case noup "wmdgpu wmdgpuprobe wmdgpunoup" "virtio-gpu-gl-pci" "gtk,gl=on" "$STOP"
NF=$(field noup "first bad="); NL=$(field noup "last bad=")
echo "   first bad=${NF:-?} last bad=${NL:-?}"
[ "${NF:-0}" -ge 50000 ] 2>/dev/null && [ "${NL:-0}" -ge 50000 ] 2>/dev/null && ok "control: a missing upload leaves ${NF} / ${NL} pixels wrong" || bad "control: noup not detected (${NF:-none} / ${NL:-none})"

echo "== control wmdgpunodmg: the repainted rectangles are never uploaded -> the equality check must FAIL"
run_case nodmg "wmdgpu wmdgpuprobe wmdgpunodmg" "virtio-gpu-gl-pci" "gtk,gl=on" "$STOP"
ND=$(field nodmg "dmg bad=")
echo "   dmg bad=${ND:-?}"
[ "${ND:-0}" -ge 4000 ] 2>/dev/null && ok "control: dropped damage leaves ${ND} pixels stale" || bad "control: nodmg not detected (${ND:-none})"

echo "== control wmdgpushift: every quad drawn one pixel to the right -> the equality check must FAIL"
run_case shift "wmdgpu wmdgpuprobe wmdgpushift" "virtio-gpu-gl-pci" "gtk,gl=on" "$STOP"
SF=$(field shift "first bad="); SL=$(field shift "last bad=")
echo "   first bad=${SF:-?} last bad=${SL:-?}"
[ "${SF:-0}" -ge 100000 ] 2>/dev/null && [ "${SL:-0}" -ge 100000 ] 2>/dev/null && ok "control: a one pixel shift leaves ${SF} / ${SL} pixels wrong (the check is pixel exact)" || bad "control: shift not detected (${SF:-none} / ${SL:-none})"

echo "== control wmdgpuclipbad: the damage box is two pixels too small -> the equality check must FAIL"
run_case clipbad "wmdgpu wmdgpuprobe wmdgpuclipbad" "virtio-gpu-gl-pci" "gtk,gl=on" "$STOP"
XB=$(field clipbad "clip bad=")
echo "   clip bad=${XB:-?}"
[ "${XB:-0}" -ge 100 ] 2>/dev/null && ok "control: a box two pixels short leaves ${XB} stale pixels" || bad "control: clipbad not detected (${XB:-none})"

echo "== control wmdgpupresentbad: the scan-out names a wrong resource id -> the host trace must show it"
run_case presbad "wmdgpu wmdgpuprobe wmdgpupresentbad" "virtio-gpu-gl-pci" "gtk,gl=on" "$STOP"
XO=$(field presbad "present ok="); XF=$(field presbad "clip bad=")
echo "   present ok=${XO:-?} clip bad=${XF:-?}"
BS=$(grep -a -c "virtio_gpu_cmd_set_scanout id 0, res 0x7777" "$T/presbad.trace" 2>/dev/null); B50=$(grep -a -c "virtio_gpu_cmd_set_scanout id 0, res 0x50," "$T/presbad.trace" 2>/dev/null)
echo "   host trace: scan-out binds of 0x7777=${BS:-?} of the target=${B50:-?} (QEMU 7.2 answers OK for an unknown id)"
[ "${BS:-0}" -ge 1 ] && [ "${B50:-1}" = "0" ] && ok "control: the host trace shows a scan-out of resource 0x7777 and never of the target, so the wrong binding is caught" || bad "control: wrong binding not visible at the host (0x7777=${BS:-?} target=${B50:-?})"

echo "== control wmdgpunoclip: every box becomes a full composition (the behaviour before r936)"
run_case noclip "wmdgpu wmdgpuprobe wmdgpunoclip" "virtio-gpu-gl-pci" "gtk,gl=on" "$STOP"
NB=$(field noclip "clip bad="); NP=$(field noclip "clip px="); NF2=$(field noclip "clip full px="); NR=$(field noclip "clip frames=")
echo "   clip bad=${NB:-?} px=${NP:-?} full px=${NF2:-?} box frames=${NR:-?}"
[ "${NB:-x}" = "0" ] && [ "${NR:-x}" = "0" ] && ok "control: without clipping the picture is exact but no box frame is composed" || bad "control: noclip bad=${NB:-?} box frames=${NR:-?}"
[ "${NP:-0}" -ge "${NF2:-1}" ] 2>/dev/null && [ "${NF2:-0}" -gt 0 ] && ok "control: without clipping ${NP} pixels are composed (a full frame is ${NF2})" || bad "control: noclip composes only ${NP:-?} pixels"

echo "== control 2D-only device: no virgl offered"
run_case flat "wmdgpu wmdgpuprobe" "virtio-gpu-pci" "none" "$STOP"
has flat "no gl" && ok "control: virtio-gpu-pci without GL: the service reports it and does nothing" || bad "control: 2D device not reported"
has flat "setup=" && bad "control: 3D setup ran on a 2D device" || ok "control: no 3D submit on a 2D device"

echo "== control default: no word, no compositor traffic"
run_case off "" "virtio-gpu-gl-pci" "gtk,gl=on" "^vgpu: "
sleep 2
if ! grep -aq "^vgpu: bdf" "$T/off.txt"; then bad "control: virtio-gpu did not come up, the check proves nothing"
elif grep -aq "^vgpu3d: wm" "$T/off.txt"; then bad "control: wm lines without the word"
else ok "control: word absent -> no vgpu3d wm output"; fi

summary_emit "$pass" "$fail" 34
