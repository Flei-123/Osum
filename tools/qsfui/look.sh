#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/qsfui/look.sh -- quick settings look (Windows 11): one uniform plate per tile, label outside it, icon + on-accent contrast on
# active tiles, flat icon buttons, slider value == system value, battery button
# opens the power page. Counter-proof: the tree before this change must go red.
#   bash tools/qsfui/look.sh [<keep-dir>]      QSLOOK_OLD=<ref> (default 629409795), QSLOOK_NOCP=1 skips the counter-proof
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
ROOT=$(pwd)
KEEP=${1:-}
D=$(mktemp -d)
trap 'cd "$ROOT"; [ -n "${OLDWT:-}" ] && git worktree remove --force "$OLDWT" >/dev/null 2>&1; rm -rf "$D"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
command -v iasl >/dev/null 2>&1 || { echo "  SKIP  iasl missing"; exit 0; }

# a discharging 5000-unit battery: qs only shows the battery button when the machine has one
sed 's/@FULL@/5000/g; s/@STATE@/1/; s/@RATE@/0x200/; s/@REM@/2500/; s/@VOLT@/0x2A30/' tools/battery/asl/plain.asl > "$D/bat.asl"
( cd "$D" && iasl bat.asl > bat.iasl.txt 2>&1 ) || { bad "bat.asl does not compile"; exit 1; }
cp tools/acpibl/asl/backlight.aml "$D/backlight.aml"
export EH_QEMU_EXTRA="-acpitable file=$D/backlight.aml -acpitable file=$D/bat.aml"
export EH_APPEND="${EH_APPEND:-} acpiev"

head_script() {
    cat <<'EOF'
warteauf 'taskbar: steht|taskbar: geom' || 120
warte 5
taste meta_l-a
warteauf 'qs: open' || 30
warte 2
foto 01-open
klickauf qskachel5
warte 2
foto 02-on
EOF
}
{ head_script; cat <<'EOF'
klickauf qsbat
warteauf 'qs: power page' || 20
warte 2
foto 03-power
klickauf qspw2
warte 2
foto 04-pick
taste esc
warte 2
EOF
} > "$D/script.txt"
{ head_script; echo "taste esc"; echo "warte 2"; } > "$D/script-old.txt"

shoot() { # <tree> <outdir> <scale> <mode> <res> <script>
    ( cd "$1" && DESIGNBUILD="$2.build" /root/jarvis/bin/heavy bash tools/design/eh6.sh "$2" res="$5" uiscale="$3" mode="$4" accel=kvm tafel=nein \
        drehbuch="$6" > "$2.log" 2>&1 )
}
shoot "$ROOT" "$D/s1" 1 dark 1280x800 "$D/script.txt" &
shoot "$ROOT" "$D/s2" 2 light 1920x1080 "$D/script.txt" &
if [ -z "${QSLOOK_NOCP:-}" ]; then
    REF=${QSLOOK_OLD:-629409795}
    OLDWT="$D/oldwt"
    git worktree add --detach "$OLDWT" "$REF" >/dev/null 2>&1
    ( cd "$OLDWT" && firnenv_prepare_old_tree . >/dev/null 2>&1 )
    shoot "$OLDWT" "$D/old" 1 dark 1280x800 "$D/script-old.txt" &
fi
wait

for sc in 1 2; do
    echo "== scale $sc"
    S="$D/s$sc"
    [ -s "$S/01-open.ppm" ] || { bad "scale $sc: no pictures ($(tail -n 2 "$S.log" | tr '\n' ' '))"; continue; }
    r=$(python3 -I tools/qsfui/look.py "$S/serial.txt" "$S/01-open.ppm" "$S/02-on.ppm" "$sc" "$S/03-power.ppm" 2>&1)
    printf '%s\n' "$r"
    pass=$((pass + $(printf '%s\n' "$r" | grep -c '^OK'))); fail=$((fail + $(printf '%s\n' "$r" | grep -c '^FAIL')))
    if [ -n "$KEEP" ]; then mkdir -p "$KEEP/s$sc"; cp "$S"/*.ppm "$S/serial.txt" "$KEEP/s$sc/" 2>/dev/null; fi
done
# the Wi-Fi tile symbol: Fluent numbers its Wi-Fi glyphs by missing bars, WIFI_4 is only the dot (the Surface photo showed it)
if grep -q 'return ds_icons_names.WIFI_1$' kernel/user/qsnet/qsnlink.fi && ! grep -q 'ds_icons_names.WIFI_4' kernel/user/qsnet/qsnlink.fi; then
    ok "the connected Wi-Fi tile uses the full fan glyph (WIFI_1), not the lone-dot WIFI_4"
else bad "the connected Wi-Fi tile glyph is not WIFI_1"; fi
if [ -z "${QSLOOK_NOCP:-}" ]; then
    echo "== counter-proof: $REF must go red"
    if [ -s "$D/old/01-open.ppm" ]; then
        r=$(python3 -I tools/qsfui/look.py "$D/old/serial.txt" "$D/old/01-open.ppm" "$D/old/02-on.ppm" 1 2>&1)
        printf '%s\n' "$r" | grep '^FAIL' | head -6 | sed 's/^/  (old) /'
        fo=$(printf '%s\n' "$r" | grep -c '^FAIL')
        if [ "$fo" -ge 1 ]; then ok "counter-proof: $REF has $fo red checks"; else bad "counter-proof stayed green"; fi
        [ -n "$KEEP" ] && { mkdir -p "$KEEP/old"; cp "$D"/old/*.ppm "$D/old/serial.txt" "$KEEP/old/" 2>/dev/null; }
    else
        bad "counter-proof: no pictures from $REF ($(tail -n 2 "$D/old.log" | tr '\n' ' '))"
    fi
fi
echo; echo "QSLOOK: $pass passed, $fail failed"
[ "$fail" = 0 ]
