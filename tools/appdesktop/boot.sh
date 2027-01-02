#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/appdesktop/boot.sh <image> <guest app script> <outdir> [host steps script]
# Boots a full ODB=1 image (tools/appdesktop/build.sh), logs in, starts the app on the real desktop and takes
# screenshots. The steps script gets <outdir> and the QEMU monitor socket and drives the pointer.
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
IMG=${1:?image}; APP=${2:?guest app script}; OUT=${3:?outdir}; STEPS=${4:-}
TOKEN=${ODB_TOKEN_FILE:-/root/abbilder/odb.token}
LOGIN_PASSWORD=startkennwort
APP_WAIT_S=${APP_WAIT_S:-90}
mkdir -p "$OUT"
D=$(mktemp -d)
cleanup() { bash "$ROOT/tools/odbc/qemu.sh" stop "$D" > /dev/null 2>&1; rm -rf "$D"; }
trap cleanup EXIT
cp --reflink=auto "$IMG" "$D/disk.img" || exit 1
# A root this large does not fit the loader's RAM-root module: boot the first entry from the root partition instead.
ESP="$D/disk.img@@1048576"
mcopy -i "$ESP" ::/osboot.cfg "$D/full.cfg" || exit 1
awk '/^entry / { n++ } n == 0 && /^(timeout|default) / { print } n == 1 && $0 != "module /root.img"' "$D/full.cfg" > "$D/osboot.cfg"
mcopy -o -i "$ESP" "$D/osboot.cfg" ::/osboot.cfg || exit 1
SOCK=$D/mon.sock
QEMU_DRIVE=ahci QEMU_EXTRA="-monitor unix:$SOCK,server,nowait" \
    bash tools/odbc/qemu.sh start "$D/disk.img" "$D" "${SMP:-4}" "${MEM:-4096}" || exit 1
ODBC=(python3 -I "$ROOT/tools/odbc/odbc.py" --port "unix:$D/odb.sock" --token-file "$TOKEN")
shot() { printf 'screendump %s\n' "$OUT/$1.ppm" | socat -t10 - "UNIX-CONNECT:$SOCK" > /dev/null 2>&1; sleep 3; }
"${ODBC[@]}" wait 300 > /dev/null || { echo "appdesktop: the guest agent never answered"; cp "$D/com1.log" "$OUT/"; exit 1; }
sleep 10
shot login
"${ODBC[@]}" input text "$LOGIN_PASSWORD" > /dev/null
"${ODBC[@]}" input key Enter > /dev/null
sleep 15
shot desktop
"${ODBC[@]}" push "$APP" /tmp/app.sh > /dev/null || exit 1
"${ODBC[@]}" exec "/bin/sh /tmp/app.sh" > "$OUT/app.log" 2>&1
sleep "$APP_WAIT_S"
shot app
[ -z "$STEPS" ] || bash "$STEPS" "$OUT" "$SOCK"
"${ODBC[@]}" exec "/bin/cat /tmp/app.log" > "$OUT/guest-app.log" 2>&1
cp "$D/com1.log" "$OUT/"
for f in "$OUT"/*.ppm; do python3 -I -c 'import sys; from PIL import Image; Image.open(sys.argv[1]).save(sys.argv[2])' "$f" "${f%.ppm}.png" && rm "$f"; done
echo "appdesktop: screenshots in $OUT"
