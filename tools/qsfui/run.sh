#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/qsfui/run.sh -- the quick settings panel in QEMU, scale 1 dark and scale 2 light: measures of the mockup, tiles and
# sliders that act, the pages behind the battery and the power button, keyboard, and the same look after six theme switches.
#   bash tools/qsfui/run.sh [1] [2]        QSFUI_OUT=<dir> keeps the pictures and the serial lines
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/summary.sh
summary_begin QSFUI
TMPD=$(mktemp -d)
trap 'rm -rf "$TMPD"; summary_guard' EXIT
export DESIGNBUILD="$TMPD/build"
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
command -v iasl >/dev/null 2>&1 || { summary_note "skipped (iasl missing)"; exit 0; }
SCALES=${*:-"1 2"}
TILING=5; DARK=3        # tiles of kernel/user/qspanel/qptiles.fi
THEME_SWITCHES=6        # even: the panel ends in the theme it started with

# a discharging 5000-unit battery and a backlight: the panel shows only what the machine has
sed 's/@FULL@/5000/g; s/@STATE@/1/; s/@RATE@/0x200/; s/@REM@/2500/; s/@VOLT@/0x2A30/' tools/battery/asl/plain.asl > "$TMPD/bat.asl"
( cd "$TMPD" && iasl bat.asl > bat.iasl.txt 2>&1 ) || { bad "bat.asl does not compile"; summary_emit "$pass" "$fail"; exit; }
export EH_QEMU_EXTRA="-acpitable file=$PWD/tools/acpibl/asl/backlight.aml -acpitable file=$TMPD/bat.aml"
export EH_APPEND="${EH_APPEND:-} acpiev"

{
    cat <<EOF
warteauf 'taskbar: steht|taskbar: geom' || 120
warte 5
taste meta_l-a
warteauf 'qs: open' || 30
warte 2
foto 01-open
klickauf qskachel$TILING
warte 2
foto 02-tile
klickauf hellspur
warte 2
foto 03-slider
EOF
    for _ in $(seq $THEME_SWITCHES); do echo "klickauf qskachel$DARK"; echo "warte 3"; done
    cat <<'EOF'
foto 04-themes
klickauf qsbat
warteauf 'qs: power page' || 20
warte 2
foto 05-power
klickauf qspw2
warte 2
klickauf qsback
warte 2
klickauf qsoff
warteauf 'qs: offrow n=' || 20
warte 2
foto 06-off
taste esc
warteauf 'qs: closed by escape' || 20
marke 'qs: open '
taste meta_l-a
warteneu 'qs: open ' || 20
taste meta_l-a
warteauf 'qs: closed by hotkey' || 20
marke 'qs: open '
klickauf netz
warteneu 'qs: open ' || 20
klickauf netz
warteauf 'qs: closed by button' || 20
warte 2
EOF
} > "$TMPD/script.txt"

# judge <what> <check.py arguments...>
judge() {
    local what=$1 out; shift
    if out=$(python3 -I tools/qsfui/check.py "$@" 2>&1); then ok "$what ($(grep -c '^OK' <<< "$out") points)"
    else bad "$what"; grep -v '^OK' <<< "$out" | head -8 | sed 's/^/        /'; fi
}
said() { grep -aqE "$2" "$S" && ok "scale $sc: $1" || bad "scale $sc: $1 -- no '$2'"; }

shoot() { # <scale>
    local mode=dark res=1280x800
    [ "$1" = 1 ] || { mode=light; res=1920x1080; }
    # a key press that is lost on a loaded host (no `qs: open`) is tried once more
    for _ in 1 2; do
        rm -rf "$D"
        bash tools/design/eh6.sh "$D" res=$res uiscale="$1" mode=$mode accel=kvm tafel=nein drehbuch="$TMPD/script.txt" > "$D.log" 2>&1
        grep -aq 'qs: open ' "$S" 2>/dev/null && break
    done
    [ -z "${QSFUI_OUT:-}" ] || { mkdir -p "$QSFUI_OUT/s$1"; cp "$D"/*.ppm "$S" "$QSFUI_OUT/s$1/" 2>/dev/null; }
}

for sc in $SCALES; do
    echo "== ui_scale $sc =="
    D="$TMPD/s$sc"; S="$D/serial.txt"
    shoot "$sc"
    [ -s "$D/06-off.ppm" ] || { bad "scale $sc: no pictures ($(tail -n 2 "$D.log" | tr '\n' ' '))"; continue; }
    judge "scale $sc: measures, values and pictures of the main page" main "$S" "$sc" "$D/01-open.ppm" "$D/02-tile.ppm" "$TILING"
    if python3 -I tools/qsfui/check.py main "$S" "$sc" "$D/01-open.ppm" "$D/02-tile.ppm" "$TILING" --shift > /dev/null 2>&1; then
        bad "scale $sc: counter-proof -- shifted boxes were accepted"
    else ok "scale $sc: counter-proof -- shifted boxes are refused"; fi
    said "a click on the tiling tile reached the system" "qs: tile n=$TILING to=1 rc=0"
    bright=$(grep -aoE 'qs: bright to =[0-9]+' "$S" | head -1 | grep -oE '[0-9]+$')
    [ "${bright:-0}" -ge 95 ] && [ "$bright" -le 120 ] && ok "scale $sc: a click in the middle of the brightness slider sets $bright (10..200)" \
        || bad "scale $sc: brightness after the click: ${bright:-nothing}"
    judge "scale $sc: the panel looks the same after $THEME_SWITCHES theme switches" same "$S" "$D/03-slider.ppm" "$D/04-themes.ppm"
    if python3 -I tools/qsfui/check.py same "$S" "$D/03-slider.ppm" "$D/06-off.ppm" > /dev/null 2>&1; then
        bad "scale $sc: counter-proof -- another page passes as the same picture"
    else ok "scale $sc: counter-proof -- another page is not the same picture"; fi
    judge "scale $sc: the energy modes" power "$S" "$sc" "$D/05-power.ppm"
    said "a click on a mode reached the power service" 'qs: power prof = [0-9]+ rc='
    rows=$(grep -aoE 'qs: offrow n=[0-9]' "$S" | sort -u | wc -l)
    [ "$rows" -ge 3 ] && ok "scale $sc: the power button opens lock, restart, shut down ($rows rows)" || bad "scale $sc: $rows rows behind the power button"
    said "Escape closes the panel" 'qs: closed by escape'
    said "Super+A closes it" 'qs: closed by hotkey'
    said "a second click on the tray closes it" 'qs: closed by button'
    [ "$(grep -ac 'qs: open ' "$S")" -eq 3 ] && ok "scale $sc: Super+A and the tray open it, a closing click does not open it again" \
        || bad "scale $sc: $(grep -ac 'qs: open ' "$S") openings, want 3"
    grep -aqE 'sheet_rule_overflow|CRASH|EXCEPTION' "$S" && bad "scale $sc: lost style rules or a crash" || ok "scale $sc: no lost style rules, no crash"
done
summary_emit "$pass" "$fail"
