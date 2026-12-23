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

# Pin from the preview by mouse, then take a second capture: its preview (normal layer) must stay
# underneath the pinned picture.
same_promille() { # ppm ppm x y w h
    python3 -I -W ignore -c 'import sys
from PIL import Image, ImageChops
x, y, w, h = map(int, sys.argv[3:7])
a, b = (Image.open(p).convert("RGB").crop((x, y, x + w, y + h)) for p in sys.argv[1:3])
print(sum(1 for p in ImageChops.difference(a, b).getdata() if p == (0, 0, 0)) * 1000 // (w * h))' "$@"
}

# run_pinned <dir> [extra build.sh args...]: the pointer waits on the preview's "Pin" button.
run_pinned() {
    local dir=$1 i; shift
    local cmds=()
    for i in 1 2 3 4 5 6 7 8 9 10 11 12; do cmds+=("mon=mouse_move -120 -120"); done
    for i in 1 2 3 4 5 6 7 8 9 10; do cmds+=("mon=mouse_move 100 0"); done
    for i in 1 2 3 4 5 6 7; do cmds+=("mon=mouse_move 0 100"); done
    cmds+=("mon=mouse_move 50 20" "mon=sendkey print" "mon=warte 6" "mon=mouse_button 1" "mon=mouse_button 0"
        "mon=warte 8" "mon=screendump $dir.pinned.ppm" "mon=sendkey print" "mon=warte 6"
        "mon=screendump $dir.stacked.ppm")
    bash "$B" "$dir" kbd=yes warten=3 extra="wighalt=90" progs="$PROGS" "${cmds[@]}" "$@" > "$dir.log" 2>&1
}

# Inside both the pinned picture and the second preview.
STACK="800 500 400 180"
run_pinned "$OUT/pinui"
S="$OUT/pinui/serial.txt"
has "$S" "snip: pinned" "the preview's Pin button pins the picture"
num "a second preview was opened" "$(grep -ac 'snip: preview ready' "$S")" ge 2
num "pinned picture stays above the newer window (promille)" \
    "$(same_promille "$OUT/pinui.pinned.ppm" "$OUT/pinui.stacked.ppm" $STACK)" ge 980
if build_mutant nofloat snip/snippin.fi "    if fuiscene.set_float(true) {" "    if true {"; then
    # build.sh keeps a program that is newer than its source: the mutant then ships in the real app bundle.
    mkdir -p "$OUT/nofloat.ab" && cp "$OUT/nofloat.bin/snip.elf" "$OUT/nofloat.ab/snip.elf"
    ALLTAGBUILD="$OUT/nofloat.ab" run_pinned "$OUT/pinui_mut"
    S="$OUT/pinui_mut/serial.txt"
    num "COUNTER-PROBE: the mutant opened both previews" "$(grep -ac 'snip: preview ready' "$S")" ge 2
    num "COUNTER-PROBE: without the floating layer the newer window covers it (promille)" \
        "$(same_promille "$OUT/pinui_mut.pinned.ppm" "$OUT/pinui_mut.stacked.ppm" $STACK)" lt 900
else
    bad "COUNTER-PROBE: mutant snip build failed"
fi
