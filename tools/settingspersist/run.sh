#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/settingspersist/run.sh -- switches on Taskbar and Effects reach /etc/theme.conf although the scheme page was
# never opened (README.md).
#   /root/jarvis/bin/heavy bash tools/settingspersist/run.sh [<outdir>]
set -uo pipefail
cd "$(dirname "$0")/../.."
export VM_STOP=guest   # the check reads the disk image afterwards (tools/lib/vmstop.sh)
export FIRNLIB="$PWD/lib"
TMPD=$(mktemp -d)
trap 'rm -rf "$TMPD"' EXIT
OUT=${1:-$TMPD/out}
mkdir -p "$OUT"
export AUDIT_TIMEOUT="${AUDIT_TIMEOUT:-1700}"
pass=0; fail=0
ok()  { pass=$((pass+1)); echo "  OK    $1"; }
bad() { fail=$((fail+1)); echo "  FAIL  $1"; }
judge() { python3 -I tools/settingspersist/check.py "$1" "$2"; }

SEED='shape=osum\ndark_scheme=midnight\naccent=e0457b\n'
printf "$SEED" > "$TMPD/seed"
printf 'taskbar_clear=on\nshadow=on\nshape=osum\n' > "$TMPD/lost"
printf "taskbar_clear=on\nshadow=on\n$SEED" > "$TMPD/good"
judge "$TMPD/seed" "$TMPD/seed" > /dev/null && bad "counter-proof: an unchanged file passes" || ok "counter-proof: an unchanged file is red"
judge "$TMPD/seed" "$TMPD/lost" > /dev/null && bad "counter-proof: lost fields pass" || ok "counter-proof: lost fields are red"
judge "$TMPD/seed" "$TMPD/good" > /dev/null && ok "a saved file is green" || bad "a saved file is red"

DREH="$OUT/drehbuch.txt"
{
  echo "warte 12"
  echo "klickauf start"; echo "warte 3"
  echo "klickauf start_Settings"; echo "warte 12"
  echo "warteauf settings: nav route=settings://personalization page=0 || 90"
  python3 -I tools/settingsnav/steps.py 20
  echo "warteauf settings: rect name=tbclear || 60"; echo "warte 2"
  echo "klicksuche srecttbclear 700,400"; echo "warte 3 the switch slides and logs only the start"; echo "foto taskbar"
  python3 -I tools/settingsnav/steps.py 21
  echo "warteauf settings: rect name=efshad || 60"; echo "warte 2"
  echo "klicksuche srectefshad 700,400"; echo "warte 3 the switch slides and logs only the start"; echo "foto effects"
  echo "taste alt-f4"; echo "warte 4"
} > "$DREH"
DESIGNBUILD="${DESIGNBUILD:-$TMPD/build}" bash tools/design/audit.sh "$OUT" accel=kvm uitrace=yes \
    mode=light dark_scheme=midnight accent=e0457b halt="${PERSIST_HALT:-700}" drehbuch="$DREH" > "$OUT/audit.log" 2>&1

if [ ! -s "$OUT/serial.txt" ]; then
    bad "no serial log"; tail -5 "$OUT/audit.log"
else
    python3 -I tools/osum/mkfs.py cat "$OUT/disk.img" /etc/theme.conf > "$OUT/final.conf" 2>/dev/null
    if line=$(judge "$OUT/theme.conf" "$OUT/final.conf"); then ok "saved: $line"; else bad "saved: $line"; fi
    [ "$(grep -acE 'CRASH|EXCEPTION' "$OUT/serial.txt")" = 0 ] && ok "no crash line" || bad "crash lines in the serial log"
fi
echo "SETTINGSPERSIST: $pass passed, $fail failed"
[ "$fail" = 0 ]
