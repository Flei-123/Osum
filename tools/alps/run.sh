#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/qemu.sh
TMPD=$(mktemp -d); trap 'rm -rf "$TMPD"' EXIT
OK=0; FAIL=0
eq() { if [ "$2" = "$3" ]; then OK=$((OK+1)); printf '  ok    %s (%s)\n' "$1" "$3"; else FAIL=$((FAIL+1)); printf '  FAIL  %s: expected <%s>, got <%s>\n' "$1" "$2" "$3"; fi; }
ge() { if [ "$3" -ge "$2" ] 2>/dev/null; then OK=$((OK+1)); printf '  ok    %s (%s >= %s)\n' "$1" "$3" "$2"; else FAIL=$((FAIL+1)); printf '  FAIL  %s: expected >= %s, got <%s>\n' "$1" "$2" "$3"; fi; }
if [ -n "${ALPS_IMG:-}" ]; then IMG=$ALPS_IMG; else IMG="$TMPD/osum.mb"; ./tools/build-kernel.sh "$IMG" --stufe 0 > /dev/null || { echo "build failed"; exit 1; }; fi
timeout 90 $QEMU_X86 -kernel "$IMG" -m 256 -append "touchsim nokbd noring3 nofs" -serial "file:$TMPD/s.txt" -display none -no-reboot \
    -device isa-debug-exit,iobase=0xf4,iosize=0x04 > /dev/null 2>&1
eq "run ends cleanly" 21 "$?"
S="$TMPD/s.txt"
field() { sed -n "s/.* $2=\([0-9]*\).*/\1/p" <<< "$1"; }
L1=$(grep -a '^alpssim: abs=' "$S" | sed -n 1p)
L2=$(grep -a '^alpssim: abs=' "$S" | sed -n 2p)
T1=$(grep -a '^alpssim: touches=' "$S" | sed -n 1p)
T2=$(grep -a '^alpssim: touches=' "$S" | sed -n 2p)
echo "== 1. Alps U1: absolute mode through the vendor feature report"
eq "existing touchsim lines unchanged" 1 "$(grep -ac '^touchsim: ctrls=2 devs=3 ' "$S")"
eq "init line: 1024x640 derived from sensor lines and resolution" 1 "$(grep -ac '^i2chid: alps u1 1024x640$' "$S")"
eq "device is in absolute mode" 1 "$(sed 's/.*abs=\([0-9]*\).*/\1/' <<< "$L1")"
eq "one register write (DEV_CTRL)" 1 "$(field "$L1" writes)"
ge "register reads (4 geometry + 1 verify)" 5 "$(field "$L1" reads)"
eq "no malformed frame (checksums)" 0 "$(field "$L1" bad)"
eq "x max" 1024 "$(field "$L1" xmax)"
eq "y max" 640 "$(field "$L1" ymax)"
ge "finger frames counted as touches" 6 "$(field "$T1" touches)"
eq "pointer moves from absolute positions" 2 "$(field "$T1" moves)"
ge "button press from the report" 1 "$(field "$T1" clicks)"
eq "alpsdev: hid line shows quirk and geometry" 1 "$(grep -ac '^alpsdev: hid3 kind=2 vid=0x044e pid=0x1215 bus=2 q=0x80 alps=1024x640$' "$S")"
sed -n '/^alpssim: abs=1/,/^alpssim: touches=/p' "$S" > "$TMPD/run1.txt"
eq "dx 60 units -> 0x3c" 1 "$(grep -ac '^hidev: mouse 0x0 x=0x3c y=0x0 r=0x0$' "$TMPD/run1.txt")"
eq "dx 80, dy 60 -> 0x50 and -60 (0xc4)" 1 "$(grep -ac '^hidev: mouse 0x0 x=0x50 y=0xc4 r=0x0$' "$TMPD/run1.txt")"
eq "left button" 1 "$(grep -ac '^hidev: mouse 0x1 x=0x0 y=0x0 r=0x0$' "$TMPD/run1.txt")"
ge "two finger scroll notch" 1 "$(grep -ac '^hidev: mouse 0x0 x=0x0 y=0x0 r=0x[0-9a-f]*[1-9a-f]' "$TMPD/run1.txt")"
echo "== 2. counter-proof: device ignores the mode write"
eq "init failed line" 1 "$(grep -ac '^i2chid: alps u1 init failed$' "$S")"
eq "abs mode stays off" 0 "$(sed 's/.*abs=\([0-9]*\).*/\1/' <<< "$L2")"
eq "driver does not enable the absolute path" 0 "$(field "$L2" xmax)"
eq "absolute frames are not taken as touches" 0 "$(field "$T2" touches)"
eq "alpsdev shows no alps field in the failed run" 1 "$(grep -ac '^alpsdev: hid3 kind=2 vid=0x044e pid=0x1215 bus=2 q=0x80$' "$S")"
echo; echo "alps: $OK ok, $FAIL fail"; [ "$FAIL" -eq 0 ]
