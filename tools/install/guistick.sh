#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
#   STICK_IMG=<usb stick image> [GUI_USER=tester] [EXPECT_REASON=<n>] [DISK_MIB=2048] [DISK_OPTS=,throttling.iops-total=200] bash tools/install/guistick.sh [outdir]
#   The real stick (GPT, ESP + root partition, root on USB) as an xHCI mass-storage device, the internal disk on AHCI,
#   the GUI installer started as a normal user through su (setuid /bin/installer), then the button click.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/qemu.sh
STICK_IMG=${STICK_IMG:?STICK_IMG = stick image (raw, not xz)}
if [ -n "${1:-}" ]; then OUT=$1; mkdir -p "$OUT"; else OUT=$(mktemp -d); trap 'rm -rf "$OUT"' EXIT; fi
STICK_SRC=$STICK_IMG
STICK_IMG="$OUT/stick.img"
cp --reflink=auto "$STICK_SRC" "$STICK_IMG"
DISK_MIB=${DISK_MIB:-2048}
GUI_NAME=${GUI_NAME:-admin}
GUI_PW=${GUI_PW:-abcde}
GUI_USER=${GUI_USER:-tester}
EXPECT_REASON=${EXPECT_REASON:-}
INSTALL_WAIT=${INSTALL_WAIT:-1500}
ESP_OFFSET=1048576
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
part_extract() {
    local start size
    start=$(sfdisk -J "$1" | python3 -I -c 'import json,sys; print(json.load(sys.stdin)["partitiontable"]["partitions"][int(sys.argv[1])-1]["start"])' "$2")
    size=$(sfdisk -J "$1" | python3 -I -c 'import json,sys; print(json.load(sys.stdin)["partitiontable"]["partitions"][int(sys.argv[1])-1]["size"])' "$2")
    dd if="$1" of="$3" bs=512 skip="$start" count="$size" 2> /dev/null
}
ofs_cat() { python3 tools/osum/mkfs.py cat "$1" "$2" 2> /dev/null; }
ofs_has() { python3 tools/osum/mkfs.py list "$1" 2> /dev/null | grep -q "^$2\( \|/\)"; }
KERNEL="$OUT/stick-osum.mb"
MTOOLS_SKIP_CHECK=1 mcopy -n -i "$STICK_IMG@@$ESP_OFFSET" ::osum.mb "$KERNEL" || { echo "no kernel on the stick ESP"; exit 1; }
part_extract "$STICK_IMG" 2 "$OUT/stick-before.img"
DISK="$OUT/target.img"
rm -f "$DISK"
dd if=/dev/null of="$DISK" bs=1M seek="$DISK_MIB" 2> /dev/null
sgdisk -o -n 1:2048:+96M -t 1:EF00 -c 1:ESP -n 2:0:0 -t 2:8300 -c 2:osroot "$DISK" > "$OUT/sgdisk.log" 2>&1
SER="$OUT/serial.txt"; SOCK="$OUT/mon.sock"; rm -f "$SER" "$SOCK"
APPEND="osum vfs gfx wm wig wmhold wmdauer wighalt=3000 usb hidgen nosched noproc nofs lang=de uiscale=1 wigapp=/bin/su,$GUI_USER,-c,/bin/installer"
timeout 3300 $QEMU_X86 -m 1024 -kernel "$KERNEL" -append "$APPEND" \
    -serial "file:$SER" -display none -no-reboot \
    -device VGA,edid=on,xres=1280,yres=800,vgamem_mb=32 \
    -monitor "unix:$SOCK,server,nowait" \
    -device qemu-xhci -drive "if=none,id=stick,file=$STICK_IMG,format=raw,snapshot=off" -device usb-storage,drive=stick \
    -device ich9-ahci,id=ahci0 -drive "if=none,id=hd0,file=$DISK,format=raw${DISK_OPTS:-}" \
    -device ide-hd,drive=hd0,bus=ahci0.0 > "$OUT/qemu.log" 2>&1 &
QP=$!
trap 'kill $QP 2>/dev/null; [ -n "${1:-}" ] || rm -rf "$OUT"' EXIT
i=0
while [ $i -lt 600 ]; do
    grep -qa 'installer: ready' "$SER" 2>/dev/null && break
    kill -0 "$QP" 2>/dev/null || break
    sleep 0.5; i=$((i+1))
done
sleep 4
mon() { printf '%s\n' "$@" > "$OUT/m.txt"; python3 tools/wm/monitor.py "$SOCK" "$OUT/m.txt" > "$OUT/m.log" 2>&1; }
click() { python3 tools/themestore/click.py "$1" > "$OUT/c.txt"; python3 tools/wm/monitor.py "$SOCK" "$OUT/c.txt" > "$OUT/c.log" 2>&1; sleep 1; }
keys() { local k; for k in "$@"; do mon "sendkey $k"; sleep 0.35; done; sleep 1; }
typed() { local s=$1 i c; for ((i = 0; i < ${#s}; i++)); do c=${s:i:1}; keys "$c"; done; }
last() { grep -a 'installer: account ks=' "$SER" | tail -1 | sed 's/.*account //'; }
grep -aq 'installer: euid=0' "$SER" && ok "installer runs with root rights (setuid through su $GUI_USER)" || bad "installer lacks root rights"
grep -aq 'installer: ready n=1' "$SER" && ok "installer window up, one disk" || { bad "no installer window"; tail -3 "$SER"; }
last_button() {
    grep -aoE "installer: rect id=[0-9]+ kind=2 x=[0-9]+ y=[0-9]+ w=[0-9]+ h=[0-9]+" "$SER" | tail -1 \
        | awk '{ split($5,a,"="); split($6,b,"="); split($7,c,"="); split($8,d,"="); printf "%d,%d", 42 + a[2] + c[2]/2, 62 + b[2] + d[2]/2 }'
}
nth_entry() {
    grep -aoE "installer: rect id=[0-9]+ kind=4 x=[0-9]+ y=[0-9]+ w=[0-9]+ h=[0-9]+" "$SER" | sed -n "${1}p" \
        | awk '{ split($5,a,"="); split($6,b,"="); split($7,c,"="); split($8,d,"="); printf "%d,%d", 42 + a[2] + c[2]/2, 62 + b[2] + d[2]/2 }'
}
F1=$(nth_entry 1); F2=$(nth_entry 2); F3=$(nth_entry 3)
click "$F1"; typed "$GUI_NAME"
click "$F2"; typed "$GUI_PW"
click "$F3"; typed "$GUI_PW"
[ "$(last)" = "ks=3 go=1" ] && ok "typed name '$GUI_NAME' + password: button on" || bad "state after typing: '$(last)'"
GO=$(last_button)
[ -n "$GO" ] && ok "install button at $GO" || bad "no install button rect"
click "$GO"
i=0
while [ $i -lt 60 ] && ! grep -qa 'installer: ask=1' "$SER"; do sleep 1; i=$((i+1)); done
keys ret
i=0
while [ $i -lt 60 ] && ! grep -qa 'installer: ask=2' "$SER"; do sleep 1; i=$((i+1)); done
keys ret
i=0
while [ $i -lt "$INSTALL_WAIT" ]; do
    grep -qa 'installer: done\|installer: ERROR' "$SER" 2>/dev/null && break
    kill -0 "$QP" 2>/dev/null || break
    sleep 1; i=$((i+1))
done
sleep 3
grep -a 'installer:' "$SER" | tail -8 | sed 's/^/        /'
if [ -n "$EXPECT_REASON" ]; then
    grep -qa "installer: reason=$EXPECT_REASON " "$SER" && ok "failure cause $EXPECT_REASON reported" || bad "failure cause $EXPECT_REASON missing"
    grep -qa 'installer: done' "$SER" && bad "installer finished although a failure was expected"
else
    grep -qa 'installer: done' "$SER" && ok "installer finished" || bad "installer did not finish"
    for n in 1 2 3 4 5; do
        grep -qa "installer: step=$n " "$SER" && ok "phase $n shown" || bad "phase $n missing"
    done
    grep -qa 'installer: reason=' "$SER" && bad "failure reason reported on success"
    sgdisk -v "$DISK" 2>&1 | grep -q 'No problems found' && ok "sgdisk -v: no problems" || bad "sgdisk -v complains"
fi
kill $QP 2>/dev/null; wait $QP 2>/dev/null
part_extract "$STICK_IMG" 2 "$OUT/stick-after.img"
for f in /etc/passwd /etc/shadow /etc/group /etc/autologin; do
    if [ "$(ofs_cat "$OUT/stick-before.img" $f | sha256sum)" = "$(ofs_cat "$OUT/stick-after.img" $f | sha256sum)" ]; then
        ok "stick root: $f unchanged"
    else
        bad "stick root: $f was changed by the installer"
    fi
done
ofs_has "$OUT/stick-after.img" /etc/installed && bad "stick root: /etc/installed written (stick would hide the install entry)" || ok "stick root: no /etc/installed marker"
ofs_has "$OUT/stick-after.img" "/users/$GUI_NAME" && bad "stick root: home of '$GUI_NAME' created on the stick" || ok "stick root: no new home folder"
ofs_has "$OUT/stick-after.img" /etc/welcome.conf && ! ofs_has "$OUT/stick-before.img" /etc/welcome.conf && bad "stick root: /etc/welcome.conf added" || ok "stick root: no welcome marker"
if [ -z "$EXPECT_REASON" ]; then
    part_extract "$DISK" 2 "$OUT/target-root.img"
    ofs_cat "$OUT/target-root.img" /etc/passwd | grep -q "^$GUI_NAME:x:1000:1000:" && ok "target root: account '$GUI_NAME' in /etc/passwd" || bad "target root: account '$GUI_NAME' missing"
    ofs_cat "$OUT/target-root.img" /etc/passwd | grep -q "^root:" && ofs_cat "$OUT/target-root.img" /etc/shadow | grep -q "^root:!:" && ok "target root: root locked" || bad "target root: root not locked"
    ofs_has "$OUT/target-root.img" /etc/installed && ok "target root: /etc/installed marker" || bad "target root: /etc/installed missing"
    ofs_has "$OUT/target-root.img" /etc/autologin && bad "target root: autologin still present" || ok "target root: no autologin"
    ofs_has "$OUT/target-root.img" "/users/$GUI_NAME" && ok "target root: home of '$GUI_NAME'" || bad "target root: home of '$GUI_NAME' missing"
fi
trap - EXIT
[ -n "${1:-}" ] || rm -rf "$OUT"
echo
echo "GUISTICK: $pass passed, $fail failed"
[ "$fail" = 0 ] || exit 1
exit 0
