#!/usr/bin/env bash
set -uo pipefail
cd "$(dirname "$0")/../.."
W=${BRIDGE_W:-/tmp/bridge-newpath}
TARGET=${BRIDGE_TARGET:-https://store.fleitec.com}
KEY_FILE=${BRIDGE_KEY:-/srv/bruecke/admin.key}
rm -rf "$W"; mkdir -p "$W"
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
note(){ printf '        %s\n' "$1"; }
jget(){ python3 -c "import json,sys
try: print(json.load(sys.stdin).get('$1',''))
except Exception: print('')"; }

for t in curl python3; do
    command -v "$t" >/dev/null 2>&1 || { echo "BRIDGE: skipped, $t missing"; exit 0; }
done
python3 -c 'import cryptography' 2>/dev/null || {
    echo "BRIDGE: skipped, python-cryptography missing"; exit 0; }
[ -r "$KEY_FILE" ] || { echo "BRIDGE: skipped, $KEY_FILE not readable"; exit 0; }
VK=$(cat "$KEY_FILE")

DEVID="teststand-$$"

echo "== 1. the service is reachable from OUTSIDE =="
G=$(curl -s --max-time 10 "$TARGET/bridge/health")
if echo "$G" | grep -q '"healthy": *true'; then
    ok "GET $TARGET/bridge/health answers -- through the real certificate"
    note "$G"
else
    bad "the bridge service is not reachable over HTTPS"
    note "answer: $G"
    echo "BRIDGE: $pass passed, $fail failed"; exit 1
fi

echo "== 2. nothing works without the admin key =="
A=$(curl -s --max-time 10 "$TARGET/bridge/devices")
if echo "$A" | grep -q 'admin key missing'; then
    ok "GET /bridge/devices without key: rejected"
else
    bad "the device list was readable without a key -- $A"
fi
A=$(curl -s --max-time 10 -X POST "$TARGET/bridge/job" \
    -H 'Content-Type: application/json' \
    -d "{\"device\":\"$DEVID\",\"kind\":\"befehl\",\"ziel\":\"/bin/ls\"}")
if echo "$A" | grep -q 'admin key missing'; then
    ok "POST /bridge/job without key: rejected"
else
    bad "a job went through without a key -- $A"
fi

echo "== 3. the login: nobody gets in without approval =="
python3 - "$W" <<'PYEOF'
import sys, os
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
from cryptography.hazmat.primitives import serialization
w = sys.argv[1]
k = Ed25519PrivateKey.generate()
raw = k.private_bytes(encoding=serialization.Encoding.Raw,
                      format=serialization.PrivateFormat.Raw,
                      encryption_algorithm=serialization.NoEncryption())
pub = k.public_key().public_bytes(encoding=serialization.Encoding.Raw,
                                  format=serialization.PublicFormat.Raw)
open(os.path.join(w, "geraet.key"), "wb").write(raw)
open(os.path.join(w, "geraet.pub"), "w").write(pub.hex())
PYEOF
PUB=$(cat "$W/geraet.pub")
note "public device key ${PUB:0:16}..."

A=$(curl -s --max-time 10 -X POST "$TARGET/bridge/login" \
    -H 'Content-Type: application/json' \
    -d "{\"device_id\":\"$DEVID\",\"pubkey\":\"$PUB\",\"info\":{\"hostname\":\"teststand\",\"resolution\":\"1280x800\"}}")
CODE=$(echo "$A" | jget code)
if echo "$A" | grep -q 'pairing-needed' && [ -n "$CODE" ]; then
    ok "an unknown device gets a PAIRING CODE and nothing else"
    note "code $CODE -- the device shows it on ITS OWN screen"
else
    bad "the first login brought no pairing code -- $A"
fi

A=$(curl -s --max-time 10 -X POST "$TARGET/bridge/wait" \
    -H 'Content-Type: application/json' \
    -d "{\"device_id\":\"$DEVID\",\"token\":\"egal\"}")
if echo "$A" | grep -q 'not paired'; then
    ok "CONTROL: an unpaired device gets no work"
else
    bad "an unpaired device got an answer -- $A"
fi

echo "== 4. a WRONG code does not pair =="
A=$(curl -s --max-time 10 -X POST "$TARGET/bridge/pair" \
    -H "X-Bridge-Admin: $VK" -H 'Content-Type: application/json' \
    -d "{\"device\":\"$DEVID\",\"code\":\"000000\",\"what\":\"approve\"}")
if echo "$A" | grep -q 'code does not match'; then
    ok "a code nobody asked for is rejected"
else
    bad "a wrong code paired -- $A"
fi

echo "== 5. with the right code, then the proof of the key =="
A=$(curl -s --max-time 10 -X POST "$TARGET/bridge/pair" \
    -H "X-Bridge-Admin: $VK" -H 'Content-Type: application/json' \
    -d "{\"device\":\"$DEVID\",\"code\":\"$CODE\",\"what\":\"approve\"}")
if echo "$A" | grep -q '"paired": *true'; then
    ok "with the right code the pairing is done"
else
    bad "the pairing failed -- $A"
fi

A=$(curl -s --max-time 10 -X POST "$TARGET/bridge/login" \
    -H 'Content-Type: application/json' \
    -d "{\"device_id\":\"$DEVID\",\"pubkey\":\"$PUB\"}")
FORD=$(echo "$A" | jget challenge)
if [ -n "$FORD" ]; then
    ok "the paired device gets a RANDOM CHALLENGE"
else
    bad "no challenge -- $A"
fi

FALSCH=$(python3 -c 'print("aa"*64)')
A=$(curl -s --max-time 10 -X POST "$TARGET/bridge/login" \
    -H 'Content-Type: application/json' \
    -d "{\"device_id\":\"$DEVID\",\"pubkey\":\"$PUB\",\"challenge\":\"$FORD\",\"signature\":\"$FALSCH\"}")
if echo "$A" | grep -q 'signature invalid'; then
    ok "SECURITY PROOF: a WRONG signature is REJECTED"
else
    bad "a wrong signature got through -- $A"
fi

A=$(curl -s --max-time 10 -X POST "$TARGET/bridge/login" \
    -H 'Content-Type: application/json' \
    -d "{\"device_id\":\"$DEVID\",\"pubkey\":\"$PUB\"}")
FORD=$(echo "$A" | jget challenge)
SIG=$(python3 - "$W/geraet.key" "$DEVID" "$FORD" <<'PYEOF'
import sys
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
k = Ed25519PrivateKey.from_private_bytes(open(sys.argv[1], "rb").read())
print(k.sign(("bridge:" + sys.argv[2] + ":" + sys.argv[3]).encode()).hex())
PYEOF
)
A=$(curl -s --max-time 10 -X POST "$TARGET/bridge/login" \
    -H 'Content-Type: application/json' \
    -d "{\"device_id\":\"$DEVID\",\"pubkey\":\"$PUB\",\"challenge\":\"$FORD\",\"signature\":\"$SIG\",\"info\":{\"hostname\":\"teststand\",\"resolution\":\"1280x800\"}}")
TOKEN=$(echo "$A" | jget token)
if [ -n "$TOKEN" ]; then
    ok "the RIGHT signature brings a session token"
else
    bad "the right signature was not accepted -- $A"
fi

echo "== 6. a FOREIGN key under the same name =="
python3 - "$W" <<'PYEOF'
import sys, os
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
from cryptography.hazmat.primitives import serialization
k = Ed25519PrivateKey.generate()
pub = k.public_key().public_bytes(encoding=serialization.Encoding.Raw,
                                  format=serialization.PublicFormat.Raw)
open(os.path.join(sys.argv[1], "fremd.pub"), "w").write(pub.hex())
PYEOF
FPUB=$(cat "$W/fremd.pub")
A=$(curl -s --max-time 10 -X POST "$TARGET/bridge/login" \
    -H 'Content-Type: application/json' \
    -d "{\"device_id\":\"$DEVID\",\"pubkey\":\"$FPUB\"}")
if echo "$A" | grep -q 'key does not match the pairing'; then
    ok "SECURITY PROOF: a FOREIGN key under the same name is REJECTED"
else
    bad "a foreign key was accepted -- $A"
fi

echo "== 7. job out, image back =="
A=$(curl -s --max-time 10 -X POST "$TARGET/bridge/job" \
    -H "X-Bridge-Admin: $VK" -H 'Content-Type: application/json' \
    -d "{\"device\":\"$DEVID\",\"kind\":\"screenshot\"}")
AID=$(echo "$A" | jget id)
if [ -n "$AID" ]; then
    ok "JARVIS puts a photo job in the queue (id=$AID)"
else
    bad "the job was not accepted -- $A"
fi

T0=$(date +%s%N)
A=$(curl -s --max-time 40 -X POST "$TARGET/bridge/wait" \
    -H 'Content-Type: application/json' \
    -d "{\"device_id\":\"$DEVID\",\"token\":\"$TOKEN\"}")
MS=$(( ($(date +%s%N) - T0) / 1000000 ))
if echo "$A" | grep -q '"kind": *"screenshot"'; then
    ok "the device gets the job while waiting -- after ${MS} ms"
else
    bad "the job did not reach the device -- $A"
fi

python3 - "$W" <<'PYEOF'
import sys, os, zlib, struct
w = sys.argv[1]
bd, ht = 64, 48
roh = b""
for y in range(ht):
    roh += b"\x00" + b"".join(bytes([(x * 4) % 256, (y * 5) % 256, 128])
                              for x in range(bd))
def stueck(typ, daten):
    return (struct.pack(">I", len(daten)) + typ + daten
            + struct.pack(">I", zlib.crc32(typ + daten) & 0xFFFFFFFF))
png = (b"\x89PNG\r\n\x1a\n"
       + stueck(b"IHDR", struct.pack(">IIBBBBB", bd, ht, 8, 2, 0, 0, 0))
       + stueck(b"IDAT", zlib.compress(roh, 9))
       + stueck(b"IEND", b""))
open(os.path.join(w, "probe.png"), "wb").write(png)
PYEOF

A=$(curl -s --max-time 20 -X POST "$TARGET/bridge/result" \
    -H "X-Bridge-Device: $DEVID" -H "X-Bridge-Token: $TOKEN" \
    -H "X-Bridge-Id: $AID" -H "X-Bridge-Status: ok" \
    -H "X-Bridge-Type: image/png" \
    --data-binary "@$W/probe.png")
if echo "$A" | grep -q '"accepted": *true'; then
    ok "the device uploads the image, the server accepts it"
    note "$A"
else
    bad "the result was not accepted -- $A"
fi

curl -s --max-time 20 -H "X-Bridge-Admin: $VK" \
    "$TARGET/bridge/fetch?geraet=$DEVID&id=$AID" -o "$W/geholt.png"
if [ -s "$W/geholt.png" ] && cmp -s "$W/probe.png" "$W/geholt.png"; then
    ok "JARVIS fetches the image -- byte for byte the same ($(stat -c%s "$W/geholt.png") Oktette)"
else
    bad "the fetched image does not match the uploaded one"
fi

echo "== 8. the long poll really waits =="
T0=$(date +%s%N)
A=$(curl -s --max-time 45 -X POST "$TARGET/bridge/wait" \
    -H 'Content-Type: application/json' \
    -d "{\"device_id\":\"$DEVID\",\"token\":\"$TOKEN\"}")
MS=$(( ($(date +%s%N) - T0) / 1000000 ))
if echo "$A" | grep -q '"job": *null' && [ "$MS" -gt 20000 ]; then
    ok "without work the server keeps the request open ${MS} ms and then says null"
    note "this is the long poll -- no hammering every second"
else
    bad "the long poll did not wait (${MS} ms) -- $A"
fi

echo "== 9. the block =="
A=$(curl -s --max-time 10 -X POST "$TARGET/bridge/pair" \
    -H "X-Bridge-Admin: $VK" -H 'Content-Type: application/json' \
    -d "{\"device\":\"$DEVID\",\"what\":\"sperren\"}")
if echo "$A" | grep -q '"blocked": *true'; then
    ok "a device can be blocked"
else
    bad "blocking failed -- $A"
fi
A=$(curl -s --max-time 10 -X POST "$TARGET/bridge/login" \
    -H 'Content-Type: application/json' \
    -d "{\"device_id\":\"$DEVID\",\"pubkey\":\"$PUB\"}")
if echo "$A" | grep -q 'blocked'; then
    ok "SECURITY PROOF: a BLOCKED device can no longer log in"
else
    bad "a blocked device could log in -- $A"
fi

echo
echo "BRIDGE: $pass passed, $fail failed"
[ "$fail" -eq 0 ] || exit 1
