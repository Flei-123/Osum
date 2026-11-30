#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/summary.sh
summary_begin GPUCOMPDESK
D=$(mktemp -d)
XPID=""
cleanup() { [ -n "$XPID" ] && kill "$XPID" 2>/dev/null; rm -rf "$D"; }
trap 'cleanup; summary_guard' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }

Xvfb -displayfd 3 -screen 0 800x600x24 -nolisten tcp 3>"$D/xdisplay" >/dev/null 2>&1 &
XPID=$!
i=0
while [ ! -s "$D/xdisplay" ] && [ $i -lt 50 ]; do sleep 0.1; i=$((i+1)); done
export DISPLAY=":$(head -n1 "$D/xdisplay")"
[ "$DISPLAY" = ":" ] && { bad "Xvfb did not start"; summary_emit "$pass" "$fail" 1; exit 1; }

cat > "$D/dreh.txt" <<'DREH'
warteauf 'launcher: ready' || 90
warte 25
klick 24,780
warte 4
klickauf start_File Explorer
warte 14
fahre 1250,780
warte 40
taste f12
warte 3
DREH
run() {
    bash tools/design/capture.sh "$D/$1" uitrace=yes accel=kvm drehbuch="$D/dreh.txt" \
        "extra=wigapp=/bin/wmd,gpu=1 wighalt=150 $2" "progs=desktop taskbar settings launcher explorer edit sh echo ls cat theme wmd" \
        "qemuargs=-device virtio-gpu-gl-pci -display gtk,gl=on" > "$D/$1.log" 2>&1
    grep -a "FEHLGESCHLAGEN" "$D/$1.log" | head -3
}
gpu_stats() {
    grep -a '^wmd: gpu cycle ' "$1" | awk '{
        n++
        for (i = 1; i <= NF; i++) { split($i, kv, "=")
            if (kv[1] == "layers") { if (kv[2] > lm) lm = kv[2] }
            if (kv[1] == "compared") { cs += kv[2]; if (kv[2] > cm) cm = kv[2] }
            if (kv[1] == "differ") ds += kv[2]
            if (kv[1] == "frame_cyc") fc[n] = kv[2] }
    } END { m = 0; if (n > 0) { for (i = 1; i <= n; i++) for (j = i + 1; j <= n; j++) if (fc[j] < fc[i]) { t = fc[i]; fc[i] = fc[j]; fc[j] = t }; m = fc[int((n + 1) / 2)] }
        printf "%d %d %d %d %d %d\n", n, lm, cm, cs, ds, m }'
}
cpu_us() {
    grep -a '^wmd: cycle ' "$1" | tr ' ' '\n' | awk -F= '$1 == "compose_us" { v[++n] = $2 } END { if (n == 0) { print 0; exit } for (i = 1; i <= n; i++) for (j = i + 1; j <= n; j++) if (v[j] < v[i]) { t = v[i]; v[i] = v[j]; v[j] = t } print v[int((n + 1) / 2)] }'
}

echo "== 1. the desktop with wmd composing the client areas on the virgl GPU and judging them against wmd's own software composition =="
run gl "wmdgpu"
S="$D/gl/serial.txt"
grep -a '^wmd: gpu open\|^wmd: ready' "$S" | head -3 | sed 's/^/        /'
grep -a '^wmd: gpu cycle ' "$S" | head -4 | sed 's/^/        /'
grep -aq '^wmd: gpu open=0' "$S" && ok "wmd opened the GPU compositor through the kernel (CP_GPU_OPEN = 0)" || bad "GPU compositor did not open ($(grep -a '^wmd: gpu open' "$S" | head -1))"
read N LM CM CS DS FC < <(gpu_stats "$S")
CPUUS=$(cpu_us "$S")
echo "        gpu cycles=$N max layers=$LM largest judged area=$CM judged sum=$CS differ sum=$DS median frame cycles=$FC (cpu compose median ${CPUUS:-?} us)"
[ "${N:-0}" -ge 5 ] && ok "$N stable cycles composed on the GPU" || bad "only ${N:-0} GPU cycles"
[ "${LM:-0}" -ge 2 ] && ok "up to $LM window layers drawn as textured quads from the clients' shared buffers" || bad "only ${LM:-0} layers"
[ "${CM:-0}" -ge 5000 ] && ok "the largest judged area: $CM pixels (client interiors below the caption band, opaque pixels only)" || bad "the largest judged area is only ${CM:-0} pixels"
[ "${CS:-0}" -gt 0 ] && [ "${DS:-1}" = 0 ] && ok "$CS pixels judged over all cycles, 0 differ between the GPU picture and wmd's software composition" || bad "differing pixels: ${DS:-?} of ${CS:-0}"

echo "== 2. control wmdgpunoup: the first layer is never uploaded -> the judge must see it =="
run noup "wmdgpu wmdgpunoup"
read N2 LM2 CM2 CS2 DS2 FC2 < <(gpu_stats "$D/noup/serial.txt")
echo "        gpu cycles=$N2 judged sum=$CS2 differ sum=$DS2"
[ "${DS2:-0}" -ge 5000 ] && ok "control: a missing upload leaves $DS2 pixels wrong" || bad "control: noup not detected ($DS2)"

echo "== 3. control wmdgpushift: every quad one pixel to the right -> the judge must see it =="
run shift "wmdgpu wmdgpushift"
read N3 LM3 CM3 CS3 DS3 FC3 < <(gpu_stats "$D/shift/serial.txt")
echo "        gpu cycles=$N3 judged sum=$CS3 differ sum=$DS3"
[ "${DS3:-0}" -ge 300 ] && ok "control: a one pixel shift leaves $DS3 pixels wrong" || bad "control: shift not detected ($DS3)"

echo "== 4. control without the word: the software path is untouched =="
run off ""
S4="$D/off/serial.txt"
G4=$(grep -a -c '^wmd: gpu cycle ' "$S4")
grep -a '^wmd: gpu open' "$S4" | head -1 | sed 's/^/        /'
[ "${G4:-1}" = 0 ] && ok "control: no word -> no GPU cycle, the CPU compositor path alone" || bad "control: GPU cycles without the word ($G4)"
grep -aq '^wmd: gpu open=0' "$S4" && bad "control: the GPU compositor opened without the word" || ok "control: the kernel refuses CP_GPU_OPEN without the word"
CPUOFF=$(cpu_us "$S4")
echo "        cpu compose median ${CPUOFF:-?} us; gpu frame median ${FC:-?} cycles incl. upload and host sync (host GL is software llvmpipe here)"

summary_emit "$pass" "$fail" 9
