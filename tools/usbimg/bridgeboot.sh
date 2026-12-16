#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
#   [TEST_DIR=<test image dir>] bash tools/usbimg/bridgeboot.sh
#   BRIDGE_URL=<url> ADMIN_KEY=<file> DEVICE_KEY=<file> DEVICE_ID=osum-... [DEVICE_STORE=<json> DEVICE_NAME=<name>] bash tools/usbimg/bridgeboot.sh
#
# Boots the test image in QEMU (KVM, user networking), waits for jarvisd to sign in and asks the
# bridge (admin key, loopback) whether the device is online and paired under the expected id.
# By default, starts an ephemeral local test bridge (bridge_server.py + tlsfront.py) and
# pre-authorises a freshly generated Ed25519 device key via /bridge/pair (what=preauth), so the
# gate is self-contained and never touches production bridge state.
# Counter-check: the public image carries no device key and no Wi-Fi config (pubcheck.py).
set -uo pipefail
cd "$(dirname "$0")/../.."

SKIP_RC=125
WORK=$(mktemp -d)
QP=
SRV_PIDS=()
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }

cleanup() {
    [ -n "${QP:-}" ] && kill "$QP" 2>/dev/null
    local p
    for p in "${SRV_PIDS[@]:-}"; do [ -n "$p" ] && kill "$p" 2>/dev/null; done
    if [ -n "${KEEP:-}" ]; then
        echo "kept work dir: $WORK"
    else
        rm -rf "$WORK"
    fi
}
trap cleanup EXIT

pick_ports() {
    python3 -I -c '
import socket
s1 = socket.socket(); s1.bind(("127.0.0.1", 0)); p1 = s1.getsockname()[1]
s2 = socket.socket(); s2.bind(("127.0.0.1", 0)); p2 = s2.getsockname()[1]
s1.close(); s2.close()
print(p1, p2)
'
}

generate_device_key() {
    python3 -I - "$1" <<'PY'
import os, sys
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
from cryptography.hazmat.primitives import serialization
seed = os.urandom(32)
pub = Ed25519PrivateKey.from_private_bytes(seed).public_key().public_bytes(
    serialization.Encoding.Raw, serialization.PublicFormat.Raw)
with open(sys.argv[1], 'w') as fh:
    fh.write(seed.hex() + '\n')
os.chmod(sys.argv[1], 0o600)
print(pub.hex())
PY
}

start_local_bridge() {
    read -r HTTP_PORT TLS_PORT < <(pick_ports)
    mkdir -p "$WORK/srv"
    python3 -I tools/hwnet/mkcerts.py "$WORK/certs" jarvis.test > "$WORK/certs.log" 2>&1 \
        || { echo "mkcerts failed"; tail -5 "$WORK/certs.log"; exit 1; }
    python3 tools/bridge-server/bridge_server.py --port "$HTTP_PORT" --bind 127.0.0.1 --root "$WORK/srv" > "$WORK/server.log" 2>&1 &
    SRV_PIDS+=($!)
    python3 tools/stab/tlsfront.py --cert "$WORK/certs/good.pem" --key "$WORK/certs/good.key" \
        --port "$TLS_PORT" --upstream "$HTTP_PORT" --log "$WORK/front.log" > "$WORK/port.log" 2>&1 &
    SRV_PIDS+=($!)

    local i health=""
    for i in $(seq 1 40); do
        health=$(curl -s --max-time 2 "http://127.0.0.1:$HTTP_PORT/bridge/health" 2>/dev/null || true)
        [ -n "$health" ] && [ -s "$WORK/srv/admin.key" ] && break
        sleep 0.25
    done
    [ -n "$health" ] && [ -s "$WORK/srv/admin.key" ] \
        || { echo "local bridge failed to start"; tail -10 "$WORK/server.log"; exit 1; }

    BRIDGE_URL="http://127.0.0.1:$HTTP_PORT"
    ADMIN_KEY="$WORK/srv/admin.key"
    DEVICE_KEY="$WORK/device.key"
    PUB_HEX=$(generate_device_key "$DEVICE_KEY") || { echo "failed to generate device key"; exit 1; }
    DEVICE_ID="osum-${PUB_HEX:0:12}"

    local code
    code=$(curl -s -o "$WORK/preauth.json" -w '%{http_code}' --max-time 10 \
        -H "X-Bridge-Admin: $(cat "$ADMIN_KEY")" -H "Content-Type: application/json" \
        -d "{\"what\":\"preauth\",\"pubkey\":\"$PUB_HEX\"}" "$BRIDGE_URL/bridge/pair")
    [ "$code" = 200 ] || { echo "bridge preauth failed (HTTP $code)"; cat "$WORK/preauth.json"; exit 1; }

    # QEMU user networking routes 10.0.2.2 to host loopback; SNI verifies jarvis.test against our test CA.
    {
        printf 'server = 10.0.2.2:%s\n' "$TLS_PORT"
        sed 's/^servername[[:space:]]*=.*/servername = jarvis.test/' "${JARVIS_CONF:-assets/jarvis/permissions-dev.conf}"
    } > "$WORK/permissions.conf"
    CONF_ARG="$WORK/permissions.conf"
    ROOTS_ARG="$WORK/certs/ca.pem"
}

configure_external_bridge() {
    local miss=()
    [ -n "${DEVICE_KEY:-}" ] && [ -s "$DEVICE_KEY" ] || miss+=("DEVICE_KEY")
    [ -n "${DEVICE_ID:-}" ] || miss+=("DEVICE_ID")
    [ -n "${ADMIN_KEY:-}" ] && [ -s "$ADMIN_KEY" ] || miss+=("ADMIN_KEY")
    if [ "${#miss[@]}" -gt 0 ]; then
        echo "skipped: needs ${miss[*]} for external BRIDGE_URL=$BRIDGE_URL"
        exit "$SKIP_RC"
    fi
    CONF_ARG=${JARVIS_CONF:-assets/jarvis/permissions-dev.conf}
    ROOTS_ARG=${OTA_ROOTS:-}
}

EXTERNAL=0
if [ -n "${BRIDGE_URL:-}" ]; then
    EXTERNAL=1
    configure_external_bridge
else
    start_local_bridge
fi

TEST_DIR=${TEST_DIR:-${BAU:-}}
if [ -z "$TEST_DIR" ]; then
    TEST_DIR="$WORK/test"
    IMAGE_PROFILE=test PARTTAB=mbr JARVIS_DEVICE_KEY="$DEVICE_KEY" JARVIS_CONF="$CONF_ARG" OTA_ROOTS="$ROOTS_ARG" \
        bash tools/usbimg/build.sh "$TEST_DIR" > "$WORK/test.log" 2>&1 || { echo "test build failed"; tail -5 "$WORK/test.log"; exit 1; }
fi
IMG=$(ls "$TEST_DIR"/*usb*.img | head -1)

echo "== 1. test image boots and the bridge sees $DEVICE_ID"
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
grep -qa 'PAIRING CODE' "$WORK/ser.txt" && bad "device asked for a pairing code" || ok "device did not ask for a pairing code"
sleep 3
curl -s --max-time 10 -H "X-Bridge-Admin: $(cat "$ADMIN_KEY")" "$BRIDGE_URL/bridge/devices" > "$WORK/devices.json"
ENTRY=$(python3 -I - "$WORK/devices.json" "$DEVICE_ID" <<'PY'
import json, sys
with open(sys.argv[1]) as fh:
    d = json.load(fh)
ident = sys.argv[2]
for e in (d.get('devices', d) if isinstance(d, dict) else d):
    if isinstance(e, dict) and e.get('device_id') == ident:
        print(e.get('connected'), e.get('paired'))
PY
)
[ "$ENTRY" = "True True" ] && ok "bridge: $DEVICE_ID online and paired" || bad "bridge entry for $DEVICE_ID: '$ENTRY'"
if [ "$EXTERNAL" = 0 ]; then
    python3 -I - "$WORK/srv/pairing_book.json" "$DEVICE_ID" <<'PY' && ok "pairing book persists $DEVICE_ID as paired" || bad "pairing book missing paired $DEVICE_ID"
import json, sys
book = json.load(open(sys.argv[1]))
e = book.get(sys.argv[2], {})
sys.exit(0 if e.get('paired') is True else 1)
PY
elif [ -n "${DEVICE_STORE:-}" ] && [ -n "${DEVICE_NAME:-}" ]; then
    python3 -I - "$DEVICE_STORE" "$DEVICE_ID" "$DEVICE_NAME" <<'PY' && ok "device store pins $DEVICE_ID as $DEVICE_NAME" || bad "device store has no $DEVICE_ID as $DEVICE_NAME"
import json, sys
store, ident, name = sys.argv[1:4]
sys.exit(0 if any(d['id'] == ident and d['name'] == name for d in json.load(open(store))['devices']) else 1)
PY
fi
kill "$QP" 2>/dev/null; wait "$QP" 2>/dev/null; QP=

echo "== 2. counter-check: the public image has no pairing and no Wi-Fi secret"
PUB=${PUBLIC_DIR:-${PUBLIC_BAU:-$WORK/public}}
[ -d "$PUB" ] || { IMAGE_PROFILE=public PARTTAB=mbr bash tools/usbimg/build.sh "$PUB" > "$WORK/public.log" 2>&1 || { echo "public build failed"; tail -5 "$WORK/public.log"; exit 1; }; }
PUB_IMG=$(ls "$PUB"/*usb*.img | head -1)
python3 -I tools/usbimg/pubcheck.py "$PUB_IMG" > "$WORK/pubcheck.txt" 2>&1 && ok "pubcheck: public image clean (no device.key, no wlan.conf)" || { bad "pubcheck failed"; head -5 "$WORK/pubcheck.txt"; }
python3 -I -c "import sys; sys.exit(open(sys.argv[2], 'rb').read().count(open(sys.argv[1]).read()[:32].encode()))" "$DEVICE_KEY" "$PUB_IMG" && ok "device key seed not found in the public image bytes" || bad "device key seed present in the public image"

echo
echo "BRIDGEBOOT: $pass passed, $fail failed"
[ "$fail" = 0 ]
