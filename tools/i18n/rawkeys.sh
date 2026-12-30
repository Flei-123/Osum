#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
#   STICK_IMG=<stick image> [BOOT_SECS=90] bash tools/i18n/rawkeys.sh
set -uo pipefail
cd "$(dirname "$0")/../.."
BOOT_SECS=${BOOT_SECS:-90}
OVMF_CODE=/usr/share/OVMF/OVMF_CODE_4M.fd
OVMF_VARS=/usr/share/OVMF/OVMF_VARS_4M.fd
for tool in qemu-system-x86_64 socat tesseract python3; do
    command -v "$tool" >/dev/null 2>&1 || { echo "RAWKEYS: skipped, $tool missing"; exit 0; }
done
pass=0; fail=0
ok()  { echo "  OK    $1"; pass=$((pass+1)); }
bad() { echo "  FAIL  $1"; fail=$((fail+1)); }
D=$(mktemp -d)
QP=
trap 'kill $QP 2>/dev/null; rm -rf "$D"' EXIT
. tools/lib/stick-img.sh
need_stick_img "$D" || exit 1
KVM=(); [ -w /dev/kvm ] && KVM=(-accel kvm -cpu host)

mon() { printf '%s\n' "$1" | timeout 10 socat -t10 - "UNIX-CONNECT:$D/mon" >/dev/null 2>&1; sleep "${2:-1}"; }
shot() { mon "screendump $D/$1.ppm" 2
    python3 -I -c "from PIL import Image; Image.open('$D/$1.ppm').save('$D/$1.png')"; }

echo "== 1. capacity lint: no key over the slot, file or width limits =="
if python3 -I tools/i18nlint/check.py > "$D/lint.txt" 2>&1; then ok "$(tail -1 "$D/lint.txt")"; else bad "i18nlint"; head -5 "$D/lint.txt"; fi

echo "== 2. the checker catches raw keys (counter-proof) =="
python3 -I - "$D/fake.png" <<'PY'
import sys
from PIL import Image, ImageDraw, ImageFont
font = ImageFont.truetype("assets/osum-sans.ttf", 16)
img = Image.new("RGB", (640, 200), "white")
draw = ImageDraw.Draw(img)
for row, text in enumerate(["launcher.hint", "launcher.pinned launcher.all", "qs.net.eth qs.dark qs.sound.title"]):
    draw.text((20, 20 + row * 40), text, font=font, fill="black")
img.save(sys.argv[1])
PY
if python3 -I tools/i18n/rawkeys.py "$D/fake.png" > "$D/fake.txt" 2>&1; then bad "fake raw-key screen passed"; else ok "fake raw-key screen rejected: $(cut -d: -f2- "$D/fake.txt")"; fi

echo "== 3. booted stick: no raw message key in start menu and control centre =="
cp --reflink=auto "$STICK_IMG" "$D/stick.img"
cp "$OVMF_VARS" "$D/vars.fd"
qemu-system-x86_64 -machine q35 "${KVM[@]}" -smp 4 -m 2048 \
    -drive "if=pflash,format=raw,readonly=on,file=$OVMF_CODE" -drive "if=pflash,format=raw,file=$D/vars.fd" \
    -drive "file=$D/stick.img,format=raw,if=none,id=stick" -device qemu-xhci -device usb-storage,drive=stick,bootindex=0 \
    -device usb-kbd -device usb-tablet -device virtio-vga \
    -serial "file:$D/ser.txt" -monitor "unix:$D/mon,server,nowait" -display none -no-reboot > "$D/q.log" 2>&1 &
QP=$!
t=0
while [ "$t" -lt "$BOOT_SECS" ] && kill -0 "$QP" 2>/dev/null; do
    grep -qa 'glogin: desktop pid=' "$D/ser.txt" 2>/dev/null && break
    sleep 1; t=$((t+1))
done
sleep 25
shot desktop
mon "sendkey meta_l" 5; shot start
mon "sendkey esc" 3
mon "sendkey meta_l-a" 5; shot qs
kill "$QP" 2>/dev/null; wait "$QP" 2>/dev/null
for name in desktop start qs; do
    if [ ! -s "$D/$name.png" ]; then bad "$name: no screenshot"; continue; fi
    if out=$(python3 -I tools/i18n/rawkeys.py "$D/$name.png" 2>&1); then ok "$name: ${out#*: }"; else bad "$name: ${out#*: }"; fi
done
start_words=$(python3 -I -c "
import sys
sys.path.insert(0, 'tools/i18n')
import rawkeys
print(len(rawkeys.ocr_text('$D/start.png').split()))")
[ "${start_words:-0}" -ge 20 ] && ok "start menu has readable text ($start_words words)" || bad "start menu text not readable ($start_words words)"

echo "RAWKEYS: $pass ok, $fail fail"
[ "$fail" -eq 0 ]
