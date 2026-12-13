#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate gtktheme: the generated GTK themes and the Firefox userChrome.css match the palette sources and the sheet fits the
# launcher buffer. With GTKTHEME_QEMU=1 (WD from prep-firefox.sh in GTKTHEME_WD) Firefox boots in the guest, dark and light:
# title bar tone, Win11 caption buttons (square, flat, glyphs, red close hover). Counter-proof: without the sheet the
# round grey buttons must make the same check red.
set -uo pipefail
cd "$(dirname "$0")/../.."
python3 -I tools/gtktheme/gen.py check || exit 1
echo "PASS themes match palette sources"
SHEET_BYTES=$(stat -c %s assets/xfx/userChrome.css)
BUFFER_BYTES=$(sed -n 's/^const CHROME_CSS_MAX: u64 = \([0-9]*\)$/\1/p' kernel/user/xfxrun.fi)
[ -n "$BUFFER_BYTES" ] && [ "$SHEET_BYTES" -lt "$BUFFER_BYTES" ] || { echo "FAIL userChrome.css ($SHEET_BYTES B) does not fit the launcher buffer ($BUFFER_BYTES B)"; exit 1; }
echo "PASS userChrome.css $SHEET_BYTES B fits the launcher buffer $BUFFER_BYTES B"
[ -n "${GTKTHEME_QEMU:-}" ] || exit 0
WD=${GTKTHEME_WD:?GTKTHEME_WD needed with GTKTHEME_QEMU}
OUT=$(mktemp -d)
trap 'rm -rf "$OUT"' EXIT
fail=0
for tone in dark light; do
    CSD_THEME=Osum-$tone CSD_STEPS=tools/linuxapps/csdsteps4.sh CSD_PAINT=120 CSD_WAIT=330 \
        bash tools/linuxapps/csdbar.sh "$WD" "$OUT/$tone" > "$OUT/$tone.log" 2>&1
    python3 -I tools/gtktheme/titlebar_check.py "$OUT/$tone/idle.ppm" "$tone" || fail=1
    python3 -I tools/gtktheme/captionbuttons_check.py "$OUT/$tone" hover || fail=1
done
CSD_THEME=Osum-light CSD_NOCHROME=1 CSD_SHOTONLY=1 CSD_PAINT=120 CSD_WAIT=220 \
    bash tools/linuxapps/csdbar.sh "$WD" "$OUT/counter" > "$OUT/counter.log" 2>&1
if python3 -I tools/gtktheme/captionbuttons_check.py "$OUT/counter" > "$OUT/counter.txt" 2>&1; then
    echo "FAIL counter-proof: round buttons without the sheet passed the check"; fail=1
else
    echo "PASS counter-proof: without the sheet the check is red ($(head -1 "$OUT/counter.txt"))"
fi
exit $fail
