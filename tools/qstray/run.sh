#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/qstray/run.sh -- which page of the quick settings each tray click opens, with real left and right clicks in QEMU,
# and the battery line of the main page (percentage only in the symbol, clear gap to the words).
#   bash tools/qstray/run.sh [1] [2]      QSTRAY_OUT=<dir> keeps the pictures and the serial lines
# Scale 1: dark, discharging. Scale 2: light, charging.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/summary.sh
summary_begin QSTRAY
TMPD=$(mktemp -d)
trap 'rm -rf "$TMPD"; summary_guard' EXIT
export DESIGNBUILD="$TMPD/build"
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
command -v iasl >/dev/null 2>&1 || { summary_note "skipped (iasl missing)"; exit 0; }
SCALES=${*:-"1 2"}
export EH_APPEND="${EH_APPEND:-} acpiev"

# visit <click> <symbol> <picture>: open with one click, take a picture, close with the same click
visit() {
    printf "marke 'qs: open '\n%s %s\nwarteneu 'qs: open ' || 20\nwarte 2\nfahre 5,5\nwarte 1\nfoto %s\n" "$1" "$2" "$3"
    printf "marke 'qs: closed by button'\n%s %s\nwarteneu 'qs: closed by button' || 20\nwarte 1\n" "$1" "$2"
}
{
    printf "warteauf 'taskbar: steht|taskbar: geom' || 120\nwarte 5 the tray icons appear after the bar reports\n"
    visit klickauf netz 01-net
    visit klickauf ton 02-sound
    visit klickauf akku 03-battery
    visit rklickauf akku 04-right-battery
    cat <<'EOT'
marke 'qs: open '
klickauf akku
warteneu 'qs: open ' || 20
warte 2
klickauf qsbat
warteauf 'qs: pwmore' || 20
warte 2
fahre 5,5
warte 1
foto 05-button-battery
rklickauf netz
warte 3 the clicked page draws without a serial line of its own
foto 06-right-net
rklickauf ton
warte 3 the clicked page draws without a serial line of its own
foto 07-right-sound
marke 'qs: closed by button'
klickauf netz
warteneu 'qs: closed by button' || 20
warte 1
EOT
} > "$TMPD/script.txt"

shoot() { # <scale> <acpi battery state: 1 discharging, 2 charging>
    local mode=dark res=1280x800
    [ "$1" = 1 ] || { mode=light; res=1920x1080; }
    sed "s/@FULL@/5000/g; s/@STATE@/$2/; s/@RATE@/0x200/; s/@REM@/2500/; s/@VOLT@/0x2A30/" tools/battery/asl/plain.asl > "$TMPD/bat$1.asl"
    ( cd "$TMPD" && iasl "bat$1.asl" > "bat$1.iasl.txt" 2>&1 ) || return 1
    EH_QEMU_EXTRA="-acpitable file=$TMPD/bat$1.aml" \
        bash tools/design/eh6.sh "$D" res=$res uiscale="$1" mode=$mode accel=kvm tafel=nein ton=ja drehbuch="$TMPD/script.txt" > "$D.log" 2>&1
    [ -z "${QSTRAY_OUT:-}" ] || { mkdir -p "$QSTRAY_OUT/s$1"; cp "$D"/*.ppm "$S" "$D.log" "$QSTRAY_OUT/s$1/" 2>/dev/null; }
}

for sc in $SCALES; do
    echo "== ui_scale $sc =="
    D="$TMPD/s$sc"; S="$D/serial.txt"
    shoot "$sc" "$sc"
    [ -s "$D/07-right-sound.ppm" ] || { bad "scale $sc: no pictures ($(tail -n 2 "$D.log" | tr '\n' ' '))"; continue; }
    out=$(python3 -I tools/qstray/check.py "$S" "$sc" "$D/01-net.ppm")
    while IFS= read -r line; do
        case $line in "OK "*) ok "scale $sc: ${line#OK }" ;; "FAIL "*) bad "scale $sc: ${line#FAIL }" ;; *) echo "        $line" ;; esac
    done <<< "$out"
done
summary_emit "$pass" "$fail"
