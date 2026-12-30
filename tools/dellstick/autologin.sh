#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
#   STICK_IMG=<test stick built with AUTOLOGIN=1> [USER_NAME=tester] [BOOT_SECS=240] bash tools/dellstick/autologin.sh
set -uo pipefail
cd "$(dirname "$0")/../.."
USER_NAME=${USER_NAME:-tester}
BOOT_SECS=${BOOT_SECS:-240}
OVMF_CODE=/usr/share/OVMF/OVMF_CODE_4M.fd
OVMF_VARS=/usr/share/OVMF/OVMF_VARS_4M.fd
pass=0; fail=0
ok()  { echo "  OK    $1"; pass=$((pass+1)); }
bad() { echo "  FAIL  $1"; fail=$((fail+1)); }
D=$(mktemp -d)
trap 'kill $QP 2>/dev/null; rm -rf "$D"' EXIT
. tools/lib/stick-img.sh
AUTOLOGIN=1 need_stick_img "$D" || exit 1
QP=
KVM=(); [ -w /dev/kvm ] && KVM=(-accel kvm -cpu host)
cp --reflink=auto "$STICK_IMG" "$D/stick.img"
cp "$OVMF_VARS" "$D/vars.fd"
qemu-system-x86_64 "${KVM[@]}" -machine q35 -smp 4 -m 2048 \
    -drive "if=pflash,format=raw,readonly=on,file=$OVMF_CODE" -drive "if=pflash,format=raw,file=$D/vars.fd" \
    -drive "file=$D/stick.img,format=raw,if=none,id=stick" -device qemu-xhci -device usb-storage,drive=stick,bootindex=0 \
    -device VGA,edid=on,xres=1280,yres=800 -netdev user,id=n0 -device e1000,netdev=n0 \
    -serial "file:$D/ser.txt" -monitor "unix:$D/mon.sock,server,nowait" -display none -no-reboot > "$D/q.log" 2>&1 &
QP=$!
t=0
while [ "$t" -lt "$BOOT_SECS" ] && kill -0 "$QP" 2>/dev/null; do
    grep -qa 'jarvisd: signed in' "$D/ser.txt" 2>/dev/null && grep -qa 'glogin: desktop pid=' "$D/ser.txt" && break
    sleep 1; t=$((t+1))
done
echo "  boot wait: $t s"
grep -qa "glogin: autologin $USER_NAME" "$D/ser.txt" && ok "glogin signs $USER_NAME in by itself" || bad "no autologin line"
grep -qa 'glogin: uid=1000' "$D/ser.txt" && ok "session runs as uid 1000" || bad "session uid is not 1000"
grep -qa 'glogin: desktop pid=[0-9]' "$D/ser.txt" && ok "desktop started" || bad "desktop did not start"
grep -qa 'glogin: rect id=' "$D/ser.txt" && bad "sign-in screen was drawn" || ok "sign-in screen never drawn"
grep -qa 'jarvisd: signed in' "$D/ser.txt" && ok "bridge helper signed in" || bad "bridge helper did not sign in"
grep -qa 'PAIRING CODE' "$D/ser.txt" && bad "helper asked for a pairing code"
echo "screendump $D/shot.ppm" | socat -t10 - "UNIX-CONNECT:$D/mon.sock" > /dev/null 2>&1
sleep 2
if [ -s "$D/shot.ppm" ]; then
    python3 -I - "$D/shot.ppm" <<'PY' && ok "screen shows a desktop (not black, several colours)" || bad "screen is blank"
import sys
data = open(sys.argv[1], 'rb').read()
colors = {data[i:i + 3] for i in range(20, len(data) - 3, 997)}
sys.exit(0 if len(colors) > 12 else 1)
PY
else
    bad "no screendump"
fi
kill $QP 2>/dev/null; wait $QP 2>/dev/null; QP=
echo
echo "AUTOLOGIN: $pass passed, $fail failed"
[ "$fail" = 0 ]
