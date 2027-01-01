#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate gtktheme: the generated GTK themes and the Firefox userChrome.css match the palette sources and the sheet fits the
# launcher buffer. With GTKTHEME_QEMU=1 (WD from prep-firefox.sh in GTKTHEME_WD) Firefox boots in the guest, dark and light:
# title bar tone, Win11 caption buttons (square, flat, glyphs, red close hover). Counter-proof: without the sheet the
# round grey buttons must make the same check red. The sheet must not size the tab strip (host, with a counter-proof),
# and the strip in the screenshots keeps Firefox's height at 100 % and at the scales in GTKTHEME_SCALES (default 150 200).
set -uo pipefail
cd "$(dirname "$0")/../.."
python3 -I tools/gtktheme/gen.py check || exit 1
echo "PASS themes match palette sources"
SHEET_BYTES=$(stat -c %s assets/xfx/userChrome.css)
BUFFER_BYTES=$(sed -n 's/^const CHROME_CSS_MAX: u64 = \([0-9]*\)$/\1/p' kernel/user/fxprofile.fi)
[ -n "$BUFFER_BYTES" ] && [ "$SHEET_BYTES" -lt "$BUFFER_BYTES" ] || { echo "FAIL userChrome.css ($SHEET_BYTES B) does not fit the launcher buffer ($BUFFER_BYTES B)"; exit 1; }
echo "PASS userChrome.css $SHEET_BYTES B fits the launcher buffer $BUFFER_BYTES B"
python3 -I tools/gtktheme/tabstrip_check.py sheet assets/xfx/userChrome.css || exit 1
CAPPED=$(mktemp)
printf '#tabbrowser-tabs { max-height: 22px !important; }\n' | cat assets/xfx/userChrome.css - > "$CAPPED"
if python3 -I tools/gtktheme/tabstrip_check.py sheet "$CAPPED" > /dev/null; then
    rm -f "$CAPPED"; echo "FAIL counter-proof: a capped tab strip passed the sheet check"; exit 1
fi
rm -f "$CAPPED"
echo "PASS counter-proof: a capped tab strip makes the sheet check red"
[ -n "${GTKTHEME_QEMU:-}" ] || exit 0
WD=${GTKTHEME_WD:?GTKTHEME_WD needed with GTKTHEME_QEMU}
OUT=$(mktemp -d)
trap 'rm -rf "$OUT"' EXIT
fail=0
for tone in dark light; do
    CSD_THEME=Osum-$tone CSD_STEPS=tools/linuxapps/csdsteps4.sh CSD_PAINT=200 CSD_WAIT=330 \
        bash tools/linuxapps/csdbar.sh "$WD" "$OUT/$tone" > "$OUT/$tone.log" 2>&1
    python3 -I tools/gtktheme/titlebar_check.py "$OUT/$tone/idle.ppm" "$tone" || fail=1
    python3 -I tools/gtktheme/captionbuttons_check.py "$OUT/$tone" hover || fail=1
    python3 -I tools/gtktheme/tabstrip_check.py shot "$OUT/$tone/idle.ppm" 100 || fail=1
done
CSD_THEME=Osum-light CSD_NOCHROME=1 CSD_SHOTONLY=1 CSD_PAINT=200 CSD_WAIT=330 \
    bash tools/linuxapps/csdbar.sh "$WD" "$OUT/counter" > "$OUT/counter.log" 2>&1
if python3 -I tools/gtktheme/captionbuttons_check.py "$OUT/counter" > "$OUT/counter.txt" 2>&1; then
    echo "FAIL counter-proof: round buttons without the sheet passed the check"; fail=1
else
    echo "PASS counter-proof: without the sheet the check is red ($(head -1 "$OUT/counter.txt"))"
fi
# Strip height at 150 % and 200 % UI scale: only the idle shot, dark theme. wayd rounds the UI scale up to a whole
# wl_output scale (kernel/user/wayd/wd_scale.fi), so Firefox renders at 200 % in both runs.
for scale in ${GTKTHEME_SCALES-150 200}; do
    case $scale in
        150) kargs="edid=$(python3 -I tools/fracscale/edid.py 293 165)" ;;
        *) kargs="uiscale=$((scale / 100))" ;;
    esac
    CSD_KARGS="$kargs" CSD_SCREEN_W=1920 CSD_SCREEN_H=1080 CSD_THEME=Osum-dark CSD_SHOTONLY=1 \
        CSD_PAINT=200 CSD_WAIT=330 bash tools/linuxapps/csdbar.sh "$WD" "$OUT/scale$scale" > "$OUT/scale$scale.log" 2>&1
    python3 -I tools/gtktheme/tabstrip_check.py shot "$OUT/scale$scale/idle.ppm" 200 || fail=1
done
exit $fail
