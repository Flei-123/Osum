# SPDX-License-Identifier: GPL-2.0-only
# Section of tools/snip/run.sh (sourced): the pipette and the pinned picture.

# pixel_hex <ppm> <x> <y>: the screendump pixel as #RRGGBB
pixel_hex() {
    python3 -I -c 'import sys
from PIL import Image
print("#%02X%02X%02X" % Image.open(sys.argv[1]).convert("RGB").getpixel((int(sys.argv[2]), int(sys.argv[3]))))' "$@"
}

# Pick the colour of the start button: screendump first, then overlay -> "Colour" -> click.
PICK=()
for i in 1 2 3 4 5 6 7 8 9 10 11 12; do PICK+=("mouse_move -120 -120"); done
PICK+=("warte 2" "screendump $OUT/pick_desk.ppm" "sendkey meta_l-shift-s" "warte 14")
for i in 1 2 3 4 5 6 7; do PICK+=("mouse_move 100 0"); done
PICK+=("mouse_move 80 42" "warte 1" "mouse_button 1" "mouse_button 0" "warte 3")
for i in 1 2 3 4 5 6 7; do PICK+=("mouse_move -100 100"); done
PICK+=("mouse_move -62 43" "warte 2" "screendump $OUT/pick_overlay.ppm" "mouse_button 1" "warte 1" "mouse_button 0" "warte 10")
run_keys "$OUT/pick" "${PICK[@]}"
S="$OUT/pick/serial.txt"
has "$S" "snip: mode 3" "Colour button switched the mode"
HEX=$(sed -n 's/.*snip: color \(#[0-9A-F]*\) .*/\1/p' "$S" | head -1)
PX=$(sed -n 's/.*snip: color .* x=\([0-9]*\) .*/\1/p' "$S" | head -1)
PY=$(sed -n 's/.*snip: color .* y=\([0-9]*\).*/\1/p' "$S" | head -1)
if [ -n "$HEX" ] && [ "$HEX" = "$(pixel_hex "$OUT/pick_desk.ppm" "$PX" "$PY")" ]; then
    ok "picked colour $HEX equals the screen pixel at $PX,$PY"
else
    bad "picked colour '$HEX' differs from the screen pixel at '$PX,$PY'"
fi
if [ -n "$HEX" ] && [ "$HEX" != "$(pixel_hex "$OUT/pick_desk.ppm" 640 400)" ]; then
    ok "COUNTER-PROBE: another screen pixel has another colour"
else
    bad "COUNTER-PROBE: the pick does not tell two places apart"
fi
has "$S" "snip: clip text $HEX" "clipboard holds the hex value"
hasnt "$S" "snip: saved" "picking a colour saves no file"

# Pin through the command line: the window must be accepted on the floating layer.
run_cli "$OUT/pin" "/bin/snip,-t,-g,0,0,320,200,-o,/pin.png" kbd=yes warten=14 mon="sendkey esc" mon="warte 6"
S="$OUT/pin/serial.txt"
has "$S" "snip: saved /pin.png" "pinned capture is saved first"
has "$S" "snip: pinned" "pinned window is on the floating layer"
has "$S" "snip: pin closed" "Esc closes the pinned window"
