#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/touch/run.sh -- gate `touchptr`: a finger hides the pointer, a mouse move brings it back (QEMU, GUI stage held with wmhold).
# Word `touchinj` replays two fingers (kernel/drv/hid/hidtouchsim.fi) ~1 s into the hold; the monitor moves the mouse once the "hidden" line shows.
# Finger 0 lands on a window that opted in (F_TOUCH) and arrives as E_TOUCH_*; finger 1 lands on the desktop and stays mouse emulation.
# A later one-finger flick inside the window (no longer opted in) must scroll like a flick on Windows: pixel scroll steps while the finger moves,
# more of them after the lift (inertia), and no mouse drag (the `scroll=` counter counts those steps).
# Counter-proofs: no `touchinj` -> pointer never hidden; no mouse move -> hidden but never shown again; a kernel built without the
# pan rule -> the same flick becomes a mouse drag and scrolls nothing.
# Usage: bash tools/touch/run.sh      (TOUCHPTR_IMG=<kernel image> skips the build)
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/qemu.sh
export FIRNLIB="$PWD/lib"
TMPD=$(mktemp -d); trap 'rm -rf "$TMPD"' EXIT
OK=0; FAIL=0
eq() { if [ "$2" = "$3" ]; then OK=$((OK+1)); printf '  ok    %s (%s)\n' "$1" "$3"; else FAIL=$((FAIL+1)); printf '  FAIL  %s: expected <%s>, got <%s>\n' "$1" "$2" "$3"; fi; }
if [ -n "${TOUCHPTR_IMG:-}" ]; then IMG=$TOUCHPTR_IMG; else IMG="$TMPD/osum.mb"; ./tools/build-kernel.sh "$IMG" > /dev/null || { echo "build failed"; exit 1; }; fi
BASE="gfx wm wmhold wiglong fbres=800x600 nokbd nosched noproc nofs"
# The window server needs the fonts from a disk to start its GUI stage.
export FIRNLIB="$PWD/lib"
bash tools/mkfsfi/mkfs.sh build "$TMPD/disk.img" 4096 /lib/ /lib/mono.ttf=assets/osum-mono.ttf /lib/sans.ttf=assets/osum-sans.ttf > /dev/null 2>&1 \
    || { echo "disk image build failed"; exit 1; }
printf 'mouse_move 40 40\nmouse_move 40 40\nmouse_move 40 40\n' > "$TMPD/move.mon"
printf 'warte 1\n' > "$TMPD/idle.mon"
# run <name> <words> <monitor file> [line to wait for before the monitor commands]
run() {
    local out="$TMPD/$1.txt" sock="$TMPD/$1.sock" i=0
    cp -f "$TMPD/disk.img" "$TMPD/$1.img"
    timeout 120 $QEMU_X86 -kernel "$IMG" -m 256 -append "$2" -serial "file:$out" -display none -no-reboot -vga std -global VGA.edid=off \
        -monitor "unix:$sock,server,nowait" -drive "file=$TMPD/$1.img,format=raw,if=ide,index=0" \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 > /dev/null 2>&1 &
    local pid=$!
    while [ -n "${4:-}" ] && [ $i -lt 600 ] && ! grep -qa "$4" "$out" 2>/dev/null && kill -0 "$pid" 2>/dev/null; do sleep 0.1; i=$((i+1)); done
    python3 -I tools/wm/monitor.py "$sock" "$3" > /dev/null 2>&1
    wait "$pid"
}
count() { grep -ac "$2" "$TMPD/$1.txt"; }
echo "== 1. fingers, then a mouse move"
run mouse "$BASE touchinj" "$TMPD/move.mon" "^wm: pointer hidden by touch"
# The later scripts (palm, flick) hide the pointer again after the mouse move showed it, and the monitor's moves race with them,
# so only "again after a show" is stable: at least two hides, at least one show.
atleast() { if [ "$3" -ge "$2" ]; then OK=$((OK+1)); printf '  ok    %s (%s)\n' "$1" "$3"; else FAIL=$((FAIL+1)); printf '  FAIL  %s: expected >= %s, got %s\n' "$1" "$2" "$3"; fi; }
atleast "pointer hidden by touch: first fingers and again by a later one" 2 "$(count mouse '^wm: pointer hidden by touch')"
atleast "pointer shown by mouse move" 1 "$(count mouse '^wm: pointer shown by mouse move')"
eq "finger 0 lands on the opted-in window: E_TOUCH down (first fingers + palm finger)" 2 "$(count mouse '^wm: touch down slot=0')"
eq "finger 0 lifts: one E_TOUCH up" 1 "$(count mouse '^wm: touch up slot=0')"
eq "a finger flagged as palm: one E_TOUCH cancel" 1 "$(count mouse '^wm: touch cancel slot=0')"
# The window gets focus from the finger itself: between "no focus" and the first E_TOUCH down comes a "wm: fokus id=<that window>".
focus_by_touch() { awk '/^touchsim: no focus/ {armed=1; next} armed && /^wm: fokus id=/ {split($3,a,"="); id=a[2]} armed && /^wm: touch down slot=0/ {split($5,b,"="); print (id != "" && id == b[2]) ? "yes" : "no"; exit}' "$TMPD/$1.txt"; }
eq "background window under finger 0 takes focus when the finger lands" yes "$(focus_by_touch mouse)"
eq "finger 1 lands on the desktop: no E_TOUCH for slot 1" 0 "$(count mouse '^wm: touch down slot=1')"
echo "== 2. counter-proof: no fingers"
run nofinger "$BASE" "$TMPD/move.mon" "^wm: hold"
eq "no touch: never hidden" 0 "$(count nofinger '^wm: pointer hidden')"
eq "no touch: no E_TOUCH" 0 "$(count nofinger '^wm: touch ')"
echo "== 3. counter-proof: fingers, no mouse"
run nomouse "$BASE touchinj" "$TMPD/idle.mon"
eq "hidden by touch" 1 "$(count nomouse '^wm: pointer hidden by touch')"
eq "never shown without mouse" 0 "$(count nomouse '^wm: pointer shown')"
# The counter line printed right after a marker line, e.g. "hidin: touch  tap=0 drag=0 scroll=7 long=0 pen=0" -> value of one key.
counter() { grep -a -A1 "^touchsim: pan $2" "$TMPD/$1.txt" | sed -n "s/.* $3=\([0-9]*\).*/\1/p" | head -1; }
echo "== 4. one-finger flick: scroll with inertia"
# The first script already scrolled/dragged a little, so every claim is a difference against the "pan start" line.
gain() { echo $(( $(counter "$1" "$3" "$4") - $(counter "$1" "$2" "$4") )); }
eq "flick scrolls while the finger moves" yes "$([ "$(gain mouse start lift scroll)" -gt 0 ] && echo yes || echo no)"
eq "inertia keeps scrolling after the lift" yes "$([ "$(gain mouse lift end scroll)" -gt 0 ] && echo yes || echo no)"
eq "flick is not a mouse drag" 0 "$(gain mouse start end drag)"
echo "== 5. counter-proof: kernel without the pan rule"
NOPAN="$TMPD/lib-nopan"; mkdir -p "$NOPAN/touchgest"
for d in lib/*; do [ "$(basename "$d")" = touchgest ] || ln -s "$PWD/$d" "$NOPAN/$(basename "$d")"; done
sed 's/if d_pan_zone\[d\] != 0 \&\& get_opt(dev, O_PAN) != 0 {/if false {/' lib/touchgest/direct.fi > "$NOPAN/touchgest/direct.fi"
cp lib/touchgest/pan.fi lib/touchgest/geom.fi lib/touchgest/gest.fi "$NOPAN/touchgest/"
if cmp -s lib/touchgest/direct.fi "$NOPAN/touchgest/direct.fi"; then echo "  FAIL  control: the mutation did not change direct.fi"; FAIL=$((FAIL+1)); fi
KERNEL_FIRNLIB="$NOPAN" ./tools/build-kernel.sh "$TMPD/nopan.mb" > /dev/null || { echo "nopan build failed"; exit 1; }
REAL_IMG=$IMG; IMG="$TMPD/nopan.mb"
run nopan "$BASE touchinj" "$TMPD/idle.mon" "^touchsim: pan end"
IMG=$REAL_IMG
eq "no pan rule: the flick does not scroll" 0 "$(gain nopan start end scroll)"
eq "no pan rule: the flick drags the mouse" yes "$([ "$(gain nopan start end drag)" -gt 0 ] && echo yes || echo no)"
echo; echo "touchptr: $OK ok, $FAIL fail"; [ "$FAIL" -eq 0 ]
