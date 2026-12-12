#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/touch/run.sh -- gate `touchptr`: a finger hides the pointer, a mouse move brings it back (QEMU, GUI stage held with wmhold).
# Word `touchinj` replays two fingers (kernel/drv/hid/hidtouchsim.fi) ~1 s into the hold; the monitor moves the mouse once the "hidden" line shows.
# Finger 0 lands on a window that opted in (F_TOUCH) and arrives as E_TOUCH_*; finger 1 lands on the desktop and stays mouse emulation.
# Counter-proofs: no `touchinj` -> pointer never hidden; no mouse move -> hidden but never shown again.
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
eq "pointer hidden by touch, once" 1 "$(count mouse '^wm: pointer hidden by touch')"
eq "pointer shown by mouse move, once" 1 "$(count mouse '^wm: pointer shown by mouse move')"
eq "finger 0 lands on the opted-in window: one E_TOUCH down" 1 "$(count mouse '^wm: touch down slot=0')"
eq "finger 0 lifts: one E_TOUCH up" 1 "$(count mouse '^wm: touch up slot=0')"
eq "finger 1 lands on the desktop: no E_TOUCH for slot 1" 0 "$(count mouse '^wm: touch down slot=1')"
echo "== 2. counter-proof: no fingers"
run nofinger "$BASE" "$TMPD/move.mon" "^wm: hold"
eq "no touch: never hidden" 0 "$(count nofinger '^wm: pointer hidden')"
eq "no touch: no E_TOUCH" 0 "$(count nofinger '^wm: touch ')"
echo "== 3. counter-proof: fingers, no mouse"
run nomouse "$BASE touchinj" "$TMPD/idle.mon"
eq "hidden by touch" 1 "$(count nomouse '^wm: pointer hidden by touch')"
eq "never shown without mouse" 0 "$(count nomouse '^wm: pointer shown')"
echo; echo "touchptr: $OK ok, $FAIL fail"; [ "$FAIL" -eq 0 ]
