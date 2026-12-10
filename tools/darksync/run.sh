#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/darksync/run.sh -- one system colour scheme for Settings and Quick Settings.
#
#   /root/jarvis/bin/heavy bash tools/darksync/run.sh [<outdir>] [res=WxH]
#
# One QEMU boot (tools/design/audit.sh, light mode): open Settings > Personalization, click "Dark"
# (rect mode1), open Quick Settings (its dark tile must show on), click that tile (light again).
# tools/darksync/check.py judges the serial log (settings: scheme mode=, qs: kachel n=3 an=) and
# the taskbar / Settings window pixels of pictures 01..04, and runs its own counter-proofs.
set -uo pipefail
cd "$(dirname "$0")/../.."
OUT=""
RES=1280x800
for a in "$@"; do case "$a" in res=*) RES=${a#res=} ;; *) OUT=$a ;; esac; done
if [ -z "$OUT" ]; then OUT=$(mktemp -d); trap 'rm -rf "$OUT"' EXIT; fi
mkdir -p "$OUT"
D="$OUT/run"
mkdir -p "$D"
DREH="$OUT/drehbuch.txt"
YRES=${RES#*x}
cat > "$DREH" <<EOF
warteauf taskbar: start x= || 420
warte 8
klick 24,$((YRES-20))
warte 3
klickauf start_Settings
warte 12
warteauf settings: nav route=settings://personalization page=0 || 150
warteauf settings: rect name=mode1 || 60
warte 4
foto 01-light
marke settings: scheme mode=
klickauf srectmode1
warteneu settings: scheme mode= || 60
warte 6
foto 02-dark-by-settings
taste meta_l-a
warteauf qs: open || 30
warte 3
foto 03-qs-open
marke settings: scheme mode=
klickauf qskachel3
warteneu settings: scheme mode= || 60
warte 2
taste esc
warte 6
foto 04-light-by-qs
monitor quit
EOF
export AUDIT_TIMEOUT="${AUDIT_TIMEOUT:-1700}"
export DESIGNBUILD="${DESIGNBUILD:-$OUT/build}"
bash tools/design/audit.sh "$D" accel=kvm uitrace=yes mode=light halt=${DS_HALT:-900} res=$RES drehbuch="$DREH" > "$OUT/audit.log" 2>&1
python3 -I tools/darksync/check.py "$D/serial.txt" "$D"
rc=$?
rm -rf "$OUT/build" "$DREH"
exit $rc
