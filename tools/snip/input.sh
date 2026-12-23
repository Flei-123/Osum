# SPDX-License-Identifier: GPL-2.0-only
# Section of tools/snip/run.sh (sourced): a finger on the editor, umlauts in the text tool, "Save as".

# run_touch <dir> [extra build.sh args...]: the editor under the kernel's scripted fingers (touchinj),
# whose last script is a one-finger flick upwards inside the window.
run_touch() {
    local dir=$1; shift
    run_cli "$dir" "/bin/snip,-e" extra="wigapp=/bin/snip,-e wighalt=40 touchinj" warten=3 mon="warte 25" "$@"
}

run_touch "$OUT/touch"
has "$OUT/touch/serial.txt" "touchsim: pan end" "the finger script ran"
has "$OUT/touch/serial.txt" "snip: editor op 1" "a one-finger drag draws instead of scrolling"
if build_mutant nodrag snip/snipedit.fi "    let _f: bool = fuiscene.set_finger_drag(true)
" ""; then
    run_touch "$OUT/touch_mut" progs="$NOSNIP" xfile="$(mutant_xfile nodrag)"
    has "$OUT/touch_mut/serial.txt" "touchsim: pan end" "COUNTER-PROBE: the finger script ran on the mutant"
    hasnt "$OUT/touch_mut/serial.txt" "snip: editor op" "COUNTER-PROBE: without finger drags the flick only scrolls"
else
    bad "COUNTER-PROBE: mutant snip build failed"
fi

# Text tool and "Save as": the desktop applies /etc/keyboard.conf, so the editor is opened from the
# preview (Print, then "Edit"). The German keys ; - ' [ are oe, ss, ae, ue.
printf 'keyboard.layout=de\n' > "$OUT/keyboard.conf"
TEXT=()
for i in 1 2 3 4 5 6 7 8 9 10 11 12; do TEXT+=("mouse_move -120 -120"); done
for i in 1 2 3 4 5 6 7 8; do TEXT+=("mouse_move 100 0"); done
for i in 1 2 3 4 5 6 7; do TEXT+=("mouse_move 0 100"); done
TEXT+=("mouse_move 26 20" "sendkey print" "warte 6" "mouse_button 1" "mouse_button 0" "warte 8")
for i in 1 2; do TEXT+=("mouse_move -119 -309"); done
TEXT+=("warte 1" "mouse_button 1" "mouse_button 0" "warte 3")
TEXT+=("mouse_move -88 299" "warte 1" "mouse_button 1" "mouse_button 0" "warte 4")
for k in g r semicolon minus e spc apostrophe semicolon bracket_left; do TEXT+=("sendkey $k"); done
TEXT+=("sendkey ret" "warte 4" "screendump $OUT/text.ppm")
for i in 1 2; do TEXT+=("mouse_move 100 120"); done
TEXT+=("mouse_move 65 104" "warte 1" "mouse_button 1" "mouse_button 0" "warte 4" "screendump $OUT/saveas.ppm")
TEXT+=("sendkey b" "sendkey dot" "sendkey p" "sendkey n" "sendkey g" "sendkey ret" "warte 8")
TEXT_MONS=()
for c in "${TEXT[@]}"; do TEXT_MONS+=("mon=$c"); done
bash "$B" "$OUT/text" kbd=yes warten=3 extra="wighalt=150" progs="$PROGS" \
    xfile=/etc/keyboard.conf="$OUT/keyboard.conf" "${TEXT_MONS[@]}" > "$OUT/text.log" 2>&1
S="$OUT/text/serial.txt"
has "$S" "kbdconf: apply de" "the German keyboard layout is active"
has "$S" "snip: editor op 1" "the text landed on the picture"
has "$S" "snip: saved /users/root/Pictures/Screenshots/b.png" "Save as: a bare name lands in the screenshot folder"
num "red ink of the text on screen" "$(count_px "$OUT/text.ppm" red 350 250 900 560)" ge 100
