#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/vboxlag/visual.sh -- screendump series (visual check of the diff flush) (16.10.2026, boss: VirtualBox desktop lags/flickers when the mouse moves).
#
#   IMG=<personal image> [RES=1920x1080] [EXTRA="words"] [OUT=<dir>] bash tools/vboxlag/run.sh
#
# Boots the image like VirtualBox sees it (pc/BIOS/Limine, VGA std, 3 CPUs, PS/2 mouse), adds the kernel word `phases`, logs in,
# and prints per phase (idle / pointer over desktop / pointer over taskbar / 1 px moves) the composed frames, the frame time
# and what the copies to the card cost (count, microseconds, OCTETS). Start through /root/jarvis/bin/heavy.
set -uo pipefail
cd "$(dirname "$0")/../.."
HERE=$(pwd)/tools/vboxlag
IMG=${IMG:?set IMG=<personal image>}
RES=${RES:-1920x1080}
EXTRA="${EXTRA-}"
if [ -n "${OUT:-}" ]; then mkdir -p "$OUT"; else OUT=$(mktemp -d); trap 'rm -rf "$OUT"' EXIT; fi
D="$OUT/m"; mkdir -p "$D"
cp "$IMG" "$D/s.img"
off=$((2048*512))
mcopy -o -i "$D/s.img@@$off" ::/osboot.cfg "$D/l.orig" || exit 1
python3 -I tools/usbimg/oneentry.py "$D/l.orig" "$D/l.one" "" || exit 1
sed -i "s/^\\(cmdline .*\\)\$/\\1 $EXTRA/" "$D/l.one"
python3 -I tools/bootloader/mkcfg.py "$D/l.one" "$D/l.conf" --resolution "$RES" > /dev/null || exit 1
mcopy -o -i "$D/s.img@@$off" "$D/l.conf" ::/osboot.cfg
accel=()
[ -w /dev/kvm ] && accel=(-accel kvm -cpu host)
qemu-system-x86_64 -m 2048 "${accel[@]}" -smp 3 -M pc -vga std \
    -drive file="$D/s.img",format=raw,if=none,id=stick -device ide-hd,drive=stick \
    -nic user,model=e1000 -serial file:"$OUT/serial.txt" -display none -no-reboot \
    -monitor unix:"$D/mon",server,nowait &
qp=$!
python3 -I "$HERE/visual.py" "$D/mon" "$OUT/serial.txt" "$OUT" 180 | tee "$OUT/result.txt"
kill $qp 2>/dev/null; wait $qp 2>/dev/null
rm -f "$D/s.img"
