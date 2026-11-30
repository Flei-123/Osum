#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
#   [BAU=<personal image dir>] DEVICE_KEY=<key file> DEVICE_ID=osum-... DEVICE_NAME=<name> bash tools/usbimg/bridgeboot.sh
#
# Boots the personal image in QEMU (KVM, user networking), waits for jarvisd to sign in and asks the
# bridge (admin key, loopback) whether the device is online under the expected id and name.
# Counter-check: the public image carries no device key and no Wi-Fi config (pubcheck.py).
set -uo pipefail
cd "$(dirname "$0")/../.."
DEVICE_KEY=${DEVICE_KEY:-/root/abbilder/dell-stick-device.key}
DEVICE_ID=${DEVICE_ID:-osum-ac774eb09cc0}
DEVICE_NAME=${DEVICE_NAME:-DELL-ORIENTOS}
ADMIN_KEY=${ADMIN_KEY:-/srv/bruecke/verwalter.key}
BRIDGE_URL=${BRIDGE_URL:-http://127.0.0.1:8090}
STORE=${DEVICE_STORE:-/root/jarvis/data/bridge_devices.json}
WORK=$(mktemp -d)
trap 'kill $QP 2>/dev/null; [ -n "${KEEP:-}" ] || rm -rf "$WORK"' EXIT
QP=
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }

BAU=${BAU:-}
if [ -z "$BAU" ]; then
    BAU="$WORK/personal"
    IMAGE_PROFILE=personal PARTTAB=mbr JARVIS_DEVICE_KEY="$DEVICE_KEY" JARVIS_CONF=${JARVIS_CONF:-assets/jarvis/permissions-justin.conf} \
        bash tools/usbimg/build.sh "$BAU" > "$WORK/personal.log" 2>&1 || { echo "personal build failed"; tail -5 "$WORK/personal.log"; exit 1; }
fi
IMG=$(ls "$BAU"/*usb*.img | head -1)
echo "== 1. personal image boots and the bridge sees $DEVICE_NAME"
cp "$IMG" "$WORK/disk.img"
KVM=(); [ -w /dev/kvm ] && KVM=(-accel kvm -cpu host)
qemu-system-x86_64 "${KVM[@]}" -smp 2 -m 1024 -drive "file=$WORK/disk.img,format=raw" \
    -netdev user,id=n0 -device e1000,netdev=n0 -serial "file:$WORK/ser.txt" -display none -no-reboot > "$WORK/q.log" 2>&1 &
QP=$!
t=0
while [ "$t" -lt 600 ]; do
    grep -qa 'jarvisd: signed in' "$WORK/ser.txt" 2>/dev/null && break
    kill -0 "$QP" 2>/dev/null || break
    sleep 0.5; t=$((t+1))
done
grep -qa 'jarvisd: signed in' "$WORK/ser.txt" && ok "jarvisd signed in without a pairing code ($((t/2)) s)" || bad "jarvisd did not sign in"
grep -qa 'PAIRING CODE' "$WORK/ser.txt" && bad "device asked for a pairing code"
sleep 3
ENTRY=$(curl -s --max-time 10 -H "X-Bruecke-Verwalter: $(cat "$ADMIN_KEY")" "$BRIDGE_URL/bruecke/geraete" \
    | python3 -I -c "import json,sys
d = json.load(sys.stdin)
for e in (d.get('geraete', d) if isinstance(d, dict) else d):
    if isinstance(e, dict) and e.get('kennung') == '$DEVICE_ID': print(e.get('verbunden'), e.get('gekoppelt'))")
[ "$ENTRY" = "True True" ] && ok "bridge: $DEVICE_ID online and paired" || bad "bridge entry for $DEVICE_ID: '$ENTRY'"
python3 -I - "$STORE" "$DEVICE_ID" "$DEVICE_NAME" <<'PY' && ok "device store pins $DEVICE_ID as $DEVICE_NAME" || bad "device store has no $DEVICE_ID as $DEVICE_NAME"
import json, sys
store, ident, name = sys.argv[1:4]
sys.exit(0 if any(d['id'] == ident and d['name'] == name for d in json.load(open(store))['devices']) else 1)
PY
kill $QP 2>/dev/null; wait $QP 2>/dev/null; QP=

echo "== 2. counter-check: the public image has no pairing and no Wi-Fi secret"
PUB=${PUBLIC_BAU:-$WORK/public}
[ -d "$PUB" ] || { IMAGE_PROFILE=public PARTTAB=mbr bash tools/usbimg/build.sh "$PUB" > "$WORK/public.log" 2>&1 || { echo "public build failed"; tail -5 "$WORK/public.log"; exit 1; }; }
python3 -I tools/usbimg/pubcheck.py "$(ls "$PUB"/*usb*.img | head -1)" > "$WORK/pubcheck.txt" 2>&1 && ok "pubcheck: public image clean (no device.key, no wlan.conf)" || { bad "pubcheck failed"; head -5 "$WORK/pubcheck.txt"; }
python3 -I -c "import sys; sys.exit(open(sys.argv[2], 'rb').read().count(open(sys.argv[1]).read()[:32].encode()))" "$DEVICE_KEY" "$(ls "$PUB"/*usb*.img | head -1)" && ok "device key seed not found in the public image bytes" || bad "device key seed present in the public image"
echo
echo "BRIDGEBOOT: $pass passed, $fail failed"
[ "$fail" = 0 ]
