#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/accentsync/run.sh -- Settings > Personalization accent swatches write /etc/theme.conf without the scheme list.
#
#   /root/jarvis/bin/heavy bash tools/accentsync/run.sh [<outdir>] [res=WxH]
#
# One QEMU boot (light mode): open Personalization (the scheme list page is never built), click two accent swatches,
# open Quick Settings and check its tile labels.
# tools/accentsync/check.py judges the serial log (settings: accent hex=... rc=1) and the picture, with counter-proofs.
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
warteauf settings: rect name=accent0 || 60
warte 4
marke settings: accent hex=
klickauf srectaccent2
warteneu settings: accent hex= || 60
warte 4
foto 01-accent-a
marke settings: accent hex=
klickauf srectaccent5
warteneu settings: accent hex= || 60
warte 4
foto 02-accent-b
taste meta_l-a
warteauf qs: open || 30
warte 3
foto 03-qs-open
monitor quit
EOF
export AUDIT_TIMEOUT="${AUDIT_TIMEOUT:-1700}"
export DESIGNBUILD="${DESIGNBUILD:-$OUT/build}"
bash tools/design/audit.sh "$D" accel=kvm uitrace=yes mode=light halt=${DS_HALT:-900} res=$RES drehbuch="$DREH" > "$OUT/audit.log" 2>&1
python3 -I tools/accentsync/check.py "$D/serial.txt" "$D"
rc=$?
rm -rf "$OUT/build" "$DREH"
exit $rc
