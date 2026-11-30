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
pass=0; fail=0; total=0
SECTIONS=${GPUCOMPDESK_SECTIONS:-gl noup shift nodmg full noclip clipbad off}
want() { case " $SECTIONS " in *" $1 "*) return 0 ;; esac; return 1; }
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
            if (kv[1] == "uploads") up = kv[2]
            if (kv[1] == "up_bytes") ub = kv[2]
            if (kv[1] == "full_bytes") fb = kv[2]
            if (kv[1] == "up_cyc") uc = kv[2]
            if (kv[1] == "px") px = kv[2]
            if (kv[1] == "box_frames") bf = kv[2]
            if (kv[1] == "skipped") sk = kv[2]
            if (kv[1] == "fallback") fk = kv[2]
            if (kv[1] == "frame_cyc") fc[n] = kv[2] }
    } END { m = 0; if (n > 0) { for (i = 1; i <= n; i++) for (j = i + 1; j <= n; j++) if (fc[j] < fc[i]) { t = fc[i]; fc[i] = fc[j]; fc[j] = t }; m = fc[int((n + 1) / 2)] }
        printf "%d %d %d %d %d %d %d %d %d %d %d %d %d %d\n", n, lm, cm, cs, ds, m, up, ub, fb, uc, px, bf, sk, fk }'
}
show_bad() {
    grep -a '^wmd: gpu cycle ' "$1" | grep -v ' differ=0 ' | head -6 | cut -c1-330 | sed 's/^/        BAD /'
}
cpu_us() {
    grep -a '^wmd: cycle ' "$1" | tr ' ' '\n' | awk -F= '$1 == "compose_us" { v[++n] = $2 } END { if (n == 0) { print 0; exit } for (i = 1; i <= n; i++) for (j = i + 1; j <= n; j++) if (v[j] < v[i]) { t = v[i]; v[i] = v[j]; v[j] = t } print v[int((n + 1) / 2)] }'
}

want gl && {
echo "== 1. the desktop with wmd composing the client areas on the virgl GPU and judging them against wmd's own software composition =="
run gl "wmdgpu"
S="$D/gl/serial.txt"
grep -a '^wmd: gpu open\|^wmd: ready' "$S" | head -3 | sed 's/^/        /'
grep -a '^wmd: gpu cycle ' "$S" | head -4 | sed 's/^/        /'
show_bad "$S"
grep -aq '^wmd: gpu open=0' "$S" && ok "wmd opened the GPU compositor through the kernel (CP_GPU_OPEN = 0)" || bad "GPU compositor did not open ($(grep -a '^wmd: gpu open' "$S" | head -1))"
read N LM CM CS DS FC UPN UB FB UC PX BF SK FK < <(gpu_stats "$S")
CPUUS=$(cpu_us "$S")
echo "        gpu cycles=$N max layers=$LM largest judged area=$CM judged sum=$CS differ sum=$DS median frame cycles=$FC (cpu compose median ${CPUUS:-?} us)"
echo "        uploads=$UPN bytes sent=$UB legacy full-layer bytes=$FB upload cycles=$UC"
echo "        composed pixels=$PX box frames=$BF skipped frames=$SK full-frame fallbacks=$FK"
[ "${N:-0}" -ge 5 ] && ok "$N stable cycles composed on the GPU" || bad "only ${N:-0} GPU cycles"
[ "${LM:-0}" -ge 2 ] && ok "up to $LM window layers drawn as textured quads from the clients' shared buffers" || bad "only ${LM:-0} layers"
[ "${CM:-0}" -ge 5000 ] && ok "the largest judged area: $CM pixels (client interiors below the caption band, opaque pixels only)" || bad "the largest judged area is only ${CM:-0} pixels"
[ "${CS:-0}" -gt 0 ] && [ "${DS:-1}" = 0 ] && ok "$CS pixels judged over all cycles, 0 differ between the GPU picture and wmd's software composition" || bad "differing pixels: ${DS:-?} of ${CS:-0}"
[ "${UB:-0}" -gt 0 ] && [ "${UB:-0}" -lt "${FB:-0}" ] && ok "damage-driven upload sent $UB of $FB bytes a full upload per frame would have sent" || bad "damage upload saved nothing (sent ${UB:-?} of ${FB:-?})"
[ "${BF:-0}" -gt 0 ] && ok "$BF frames composed only inside the damaged boxes, $SK frames skipped because nothing changed" || bad "no damage-limited frame (box frames=${BF:-?} skipped=${SK:-?})"
total=$((total + 7))
}

want noup && {
echo "== 2. control wmdgpunoup: the first layer is never uploaded -> the judge must see it =="
run noup "wmdgpu wmdgpunoup"
read N2 LM2 CM2 CS2 DS2 FC2 _ < <(gpu_stats "$D/noup/serial.txt")
echo "        gpu cycles=$N2 judged sum=$CS2 differ sum=$DS2"
[ "${DS2:-0}" -ge 5000 ] && ok "control: a missing upload leaves $DS2 pixels wrong" || bad "control: noup not detected ($DS2)"
total=$((total + 1))
}

want shift && {
echo "== 3. control wmdgpushift: every quad one pixel to the right -> the judge must see it =="
run shift "wmdgpu wmdgpushift"
read N3 LM3 CM3 CS3 DS3 FC3 _ < <(gpu_stats "$D/shift/serial.txt")
echo "        gpu cycles=$N3 judged sum=$CS3 differ sum=$DS3"
[ "${DS3:-0}" -ge 300 ] && ok "control: a one pixel shift leaves $DS3 pixels wrong" || bad "control: shift not detected ($DS3)"
total=$((total + 1))
}

want nodmg && {
echo "== 4. control wmdgpunodmg: window damage is dropped, only the first full upload happens -> the judge must see stale pixels =="
run nodmg "wmdgpu wmdgpunodmg"
read N4 LM4 CM4 CS4 DS4 FC4 UPN4 UB4 FB4 _ < <(gpu_stats "$D/nodmg/serial.txt")
echo "        gpu cycles=$N4 judged sum=$CS4 differ sum=$DS4 uploads=$UPN4 bytes sent=$UB4"
[ "${DS4:-0}" -ge 1000 ] && ok "control: dropped damage leaves $DS4 stale pixels" || bad "control: nodmg not detected ($DS4)"
total=$((total + 1))
}

want full && {
echo "== 5. baseline wmdgpufull: every layer fully uploaded every frame (the behaviour before damage tracking) =="
run full "wmdgpu wmdgpufull"
read N5 LM5 CM5 CS5 DS5 FC5 UPN5 UB5 FB5 UC5 < <(gpu_stats "$D/full/serial.txt")
show_bad "$D/full/serial.txt"
echo "        gpu cycles=$N5 judged sum=$CS5 differ sum=$DS5 uploads=$UPN5 bytes sent=$UB5 upload cycles=$UC5 median frame cycles=$FC5"
[ "${CS5:-0}" -gt 0 ] && [ "${DS5:-1}" = 0 ] && ok "baseline: the full-upload path is also exact ($CS5 pixels judged, 0 differ)" || bad "baseline differs (${DS5:-?} of ${CS5:-0})"
[ "${UB5:-0}" -gt 0 ] && [ "${UB5:-0}" -eq "${FB5:-1}" ] && ok "baseline: bytes sent equal the full layers ($UB5)" || bad "baseline bytes sent ${UB5:-?} vs full ${FB5:-?}"
total=$((total + 2))
}

want noclip && {
echo "== 7. baseline wmdgpunoclip: every frame is a full composition (the behaviour before r936) =="
run noclip "wmdgpu wmdgpunoclip"
read N7 LM7 CM7 CS7 DS7 FC7 UPN7 UB7 FB7 UC7 PX7 BF7 SK7 FK7 < <(gpu_stats "$D/noclip/serial.txt")
show_bad "$D/noclip/serial.txt"
echo "        gpu cycles=$N7 judged sum=$CS7 differ sum=$DS7 composed pixels=$PX7 box frames=$BF7 skipped=$SK7 median frame cycles=$FC7"
[ "${CS7:-0}" -gt 0 ] && [ "${DS7:-1}" = 0 ] && ok "baseline: full compositions are exact ($CS7 pixels judged, 0 differ)" || bad "baseline differs (${DS7:-?} of ${CS7:-0})"
[ "${BF7:-1}" = 0 ] && [ "${SK7:-1}" = 0 ] && ok "baseline: no box frame and no skipped frame" || bad "baseline box frames=${BF7:-?} skipped=${SK7:-?}"
if [ "${N:-0}" -gt 0 ] && [ "${N7:-0}" -gt 0 ]; then
    echo "        composed pixels per cycle: box path $(( ${PX:-0} / N )) vs full path $(( ${PX7:-0} / N7 )); median frame cycles box path ${FC:-?} vs full path ${FC7:-?}"
fi
total=$((total + 2))
}

want clipbad && {
echo "== 8. control wmdgpuclipbad: every damage box two pixels too small -> the judge must see stale pixels =="
run clipbad "wmdgpu wmdgpuclipbad"
read N8 LM8 CM8 CS8 DS8 FC8 _ < <(gpu_stats "$D/clipbad/serial.txt")
echo "        gpu cycles=$N8 judged sum=$CS8 differ sum=$DS8"
[ "${DS8:-0}" -ge 50 ] && ok "control: short boxes leave $DS8 stale pixels" || bad "control: clipbad not detected ($DS8)"
total=$((total + 1))
}

want off && {
echo "== 6. control without the word: the software path is untouched =="
run off ""
S4="$D/off/serial.txt"
G4=$(grep -a -c '^wmd: gpu cycle ' "$S4")
grep -a '^wmd: gpu open' "$S4" | head -1 | sed 's/^/        /'
[ "${G4:-1}" = 0 ] && ok "control: no word -> no GPU cycle, the CPU compositor path alone" || bad "control: GPU cycles without the word ($G4)"
grep -aq '^wmd: gpu open=0' "$S4" && bad "control: the GPU compositor opened without the word" || ok "control: the kernel refuses CP_GPU_OPEN without the word"
CPUOFF=$(cpu_us "$S4")
echo "        cpu compose median ${CPUOFF:-?} us; gpu frame median ${FC:-?} cycles incl. upload and host sync (host GL is software llvmpipe here)"
total=$((total + 2))
}

summary_emit "$pass" "$fail" "$total"
