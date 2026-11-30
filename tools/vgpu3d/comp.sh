#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/qemu.sh >/dev/null 2>&1
. tools/lib/summary.sh
summary_begin VGPU3DCOMP
T=$(mktemp -d)
XPID=""
cleanup() { [ -n "$XPID" ] && kill "$XPID" 2>/dev/null; rm -rf "$T"; }
trap 'cleanup; summary_guard' EXIT
K=${VGPU3D_KERNEL:-$T/k.mb}
if [ -z "${VGPU3D_KERNEL:-}" ]; then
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
field() { grep -a "^vgpu3d: comp $2" "$T/$1.txt" | head -n1 | sed -n "s/^vgpu3d: comp $2\([0-9]*\).*/\1/p"; }
has() { grep -aq "^vgpu3d: comp $2" "$T/$1.txt"; }
STOP="^vgpu3d: comp (end|no gl|no mem)"

echo "== virgl composition: 4 layers (2 opaque, 2 alpha), 24 frames of a moving window, textured quads + blend state"
run_case gl "vgpu3dcomp" "virtio-gpu-gl-pci" "gtk,gl=on" "$STOP"
SET=$(field gl "setup="); FIRST=$(field gl "first="); READ=$(field gl "read=")
echo "   setup=${SET:-?} first=${FIRST:-?} read=${READ:-?}"
[ "${SET:-x}" = "0" ] && ok "context, 5 resources, uploads, buffer, states and shaders accepted by the host (setup 0)" || bad "setup failed at stage ${SET:-none}"
[ "${FIRST:-0}" = "1" ] && ok "first full-frame composition completed with its fence" || bad "first composition missing"
[ "${READ:-0}" = "1" ] && ok "TRANSFER_FROM_HOST_3D read the composed target back" || bad "readback failed"
FR=$(field gl "frames="); AF=$(field gl "async frames=")
[ "${FR:-0}" = "24" ] && [ "${AF:-0}" = "24" ] && ok "24 fenced and 24 unfenced frames submitted and completed" || bad "frames fenced=${FR:-?} unfenced=${AF:-?}"
MX=$(field gl "diff max="); BD=$(field gl "diff bad=")
echo "   diff max=${MX:-?} bad=${BD:-?}"
[ "${BD:-x}" = "0" ] && ok "GPU-composed target equals the CPU reference (131072 pixels, every channel within 2)" || bad "composition differs from the CPU reference (bad=${BD:-none})"
[ "${MX:-99}" -le 2 ] 2>/dev/null && ok "largest channel difference is ${MX} (host blend rounding)" || bad "channel difference too large (${MX:-none})"
for p in "x=10 y=10" "x=60 y=60" "x=270 y=100" "x=350 y=180" "x=440 y=200"; do
    L=$(grep -a "^vgpu3d: comp px $p " "$T/gl.txt" | head -n1)
    G=$(echo "$L" | sed -n 's/.*gpu=\(0x[0-9a-f]*\).*/\1/p'); C=$(echo "$L" | sed -n 's/.*cpu=\(0x[0-9a-f]*\).*/\1/p')
    [ -n "$G" ] && [ "${G:0:4}" = "${C:0:4}" ] && ok "sample ($p) gpu=$G cpu=$C" || bad "sample ($p) missing or alpha channel differs (gpu=${G:-none} cpu=${C:-none})"
done
CPU=$(field gl "cpu cyc="); BLD=$(field gl "build cyc="); SUB=$(field gl "submit cyc="); FEN=$(field gl "fenced cyc="); EMP=$(field gl "empty cyc="); SYN=$(field gl "synced cyc=")
echo "   cycles per frame: cpu compose=${CPU:-?}  gpu build=${BLD:-?}  gpu submit=${SUB:-?}  gpu fenced=${FEN:-?}  gpu synced=${SYN:-?}  empty fence=${EMP:-?}"
[ "${CPU:-0}" -gt 0 ] && [ "${BLD:-0}" -gt 0 ] && [ $(( ${BLD:-1} * 20 )) -lt "${CPU:-0}" ] && ok "guest CPU cost of a GPU frame is below 1/20 of the CPU composition (offload)" || bad "no guest CPU offload (cpu=${CPU:-?} build=${BLD:-?})"

[ "${EMP:-0}" -gt 0 ] 2>/dev/null && ok "an empty fenced submit round trip costs ${EMP} cycles (the ~10 ms of a fenced frame is host fence polling, not rendering)" || bad "empty fenced submit not measured"
[ "${SYN:-0}" -gt 0 ] && [ "${SYN:-0}" -lt "${CPU:-0}" ] 2>/dev/null && ok "wall time of a GPU frame incl. host completion (synced) ${SYN} < CPU composition ${CPU} cycles" || bad "synced GPU frame not cheaper than the CPU composition (synced=${SYN:-?} cpu=${CPU:-?})"

echo "== control vgpu3dnoblend: alpha layers drawn with the opaque blend state -> must differ from the reference"
run_case noblend "vgpu3dcomp vgpu3dnoblend" "virtio-gpu-gl-pci" "gtk,gl=on" "$STOP"
NB=$(field noblend "diff bad=")
echo "   bad=${NB:-?}"
[ "${NB:-0}" -ge 10000 ] 2>/dev/null && ok "control: without blending $NB pixels differ (the equality check would FAIL)" || bad "control: noblend not detected (${NB:-none})"

echo "== control vgpu3dnoup: layer 3 never uploaded -> must differ from the reference"
run_case noup "vgpu3dcomp vgpu3dnoup" "virtio-gpu-gl-pci" "gtk,gl=on" "$STOP"
NU=$(field noup "diff bad=")
echo "   bad=${NU:-?}"
[ "${NU:-0}" -ge 2000 ] 2>/dev/null && ok "control: a missing upload leaves $NU pixels wrong (the equality check would FAIL)" || bad "control: noup not detected (${NU:-none})"

echo "== control 2D-only device: no virgl offered"
run_case flat "vgpu3dcomp" "virtio-gpu-pci" "none" "$STOP"
has flat "no gl" && ok "control: virtio-gpu-pci without GL: driver reports it and does nothing" || bad "control: 2D device not reported"
has flat "setup=" && bad "control: 3D setup ran on a 2D device" || ok "control: no 3D submit on a 2D device"

echo "== control default: no word, no composition traffic"
run_case off "" "virtio-gpu-gl-pci" "gtk,gl=on" "^vgpu: "
sleep 2
if ! grep -aq "^vgpu: bdf" "$T/off.txt"; then bad "control: virtio-gpu did not come up, the check proves nothing"
elif grep -aq "^vgpu3d: comp" "$T/off.txt"; then bad "control: comp lines without the word"
else ok "control: word absent -> no vgpu3d comp output"; fi

summary_emit "$pass" "$fail" 19
