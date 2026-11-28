#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
#   [BAU=<usbimg build dir>] bash tools/install/dellfix.sh [outdir]
#
# Dell findings: CLI wipe message names the full command, the copy step reports progress on a
# throttled disk, the GUI install button explains why it is blocked (upper case name is lowered,
# short password blocks, empty password only warns) and stays inside the window.
set -uo pipefail
cd "$(dirname "$0")/../.."
export BOOT_KERNEL_COPY=1
. tools/lib/qemu.sh
OUT=${1:-$(mktemp -d /root/abbilder/dellfix.XXXXXX)}
[ -n "${KEEP:-}" ] || trap 'rm -rf "$OUT"' EXIT
mkdir -p "$OUT"
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
has() { grep -qaF "$2" "$1" && ok "$3" || bad "$3 -- '$2' missing"; }

echo "== 1. CLI: wipe message and copy progress on a throttled disk"
export OUT
export OTA_DRIVE=ahci
bash tools/install/build.sh "$OUT" > "$OUT/build.log" 2>&1 || { echo "build failed"; tail -10 "$OUT/build.log"; exit 1; }
run_case() {
    OUT="$OUT" bash tools/install/oneshot.sh "$1" iso "$2" "${3:-600}" > /dev/null 2>&1
    sed -i -e 's/\x1b\[[0-9;=]*[a-zA-Z]//g' "$OUT/$1.txt" 2>/dev/null
}
head -c $((256 * 1024 * 1024)) /dev/zero > "$OUT/ziel.img"
printf '\x55\xaa' | dd of="$OUT/ziel.img" bs=1 seek=510 conv=notrunc 2> /dev/null
run_case wipe "install /dev/sda --yes;exit" 300
has "$OUT/wipe.txt" "wipe: partitions exist, re-run: install /dev/sda --yes --name sda" "wipe message names the exact command"
export OTA_DRIVE_OPTS=",throttling.bps-write=800000"
run_case copy "install /dev/sda --yes --name sda;exit" 900
unset OTA_DRIVE_OPTS
has "$OUT/copy.txt" "install: step copy system" "copy step announced"
has "$OUT/copy.txt" "install: done" "install finished"
n=$(grep -ac "install: copying" "$OUT/copy.txt")
[ "$n" -ge 3 ] && ok "copy progress lines on slow disk: $n" || bad "only $n copy progress lines"
grep -a "install: copying" "$OUT/copy.txt" | tail -1 | grep -aq "MiB/s" && ok "progress line carries elapsed seconds" || bad "no elapsed seconds"

echo "== 1b. transient write errors on the target are retried"
head -c $((256 * 1024 * 1024)) /dev/zero > "$OUT/ziel.img"
printf '\x55\xaa' | dd of="$OUT/ziel.img" bs=1 seek=510 conv=notrunc 2> /dev/null
cat > "$OUT/blkdebug.conf" <<CONF
[inject-error]
event = "write_aio"
errno = "5"
sector = "100000"
once = "on"

[inject-error]
event = "read_aio"
errno = "5"
sector = "100100"
once = "on"
CONF
export OTA_DRIVE_PREFIX="blkdebug:$OUT/blkdebug.conf:"
run_case retry "install /dev/sda --yes --name sda;exit" 900
unset OTA_DRIVE_PREFIX
has "$OUT/retry.txt" "install: io retries=" "retries were needed and counted"
has "$OUT/retry.txt" "install: done" "install survives one injected write error and one read error"

echo "== 2. GUI: reasons at the button"
BAU=${BAU:-}
if [ -z "$BAU" ]; then
    BAU="$OUT/gui"
    bash tools/usbimg/build.sh "$BAU" > "$OUT/gui.log" 2>&1 || { echo "gui build failed"; tail -5 "$OUT/gui.log"; exit 1; }
fi
DISK="$OUT/gui-target.img"
truncate -s 320M "$DISK"
SER="$OUT/serial.txt"; SOCK="$OUT/mon.sock"; rm -f "$SER" "$SOCK"
APPEND="modfs osum vfs gfx wm wig wmhold wmdauer wighalt=3000 nosched noproc nofs lang=de uiscale=1 wigapp=/bin/installer"
timeout 900 $QEMU_X86 -m 512 -kernel "$BAU/osum.mb" -initrd "$BAU/root.img" -append "$APPEND" \
    -serial "file:$SER" -display none -no-reboot \
    -device VGA,edid=on,xres=1280,yres=1024,vgamem_mb=32 \
    -monitor "unix:$SOCK,server,nowait" \
    -drive "file=$DISK,format=raw,if=ide,index=0" > "$OUT/qemu.log" 2>&1 &
QP=$!
trap 'kill $QP 2>/dev/null; [ -n "${KEEP:-}" ] || rm -rf "$OUT"' EXIT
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
last() { grep -a 'installer: account ks=' "$SER" | tail -1 | sed 's/.*account //'; }
nth_entry() {
    grep -aoE "installer: rect id=[0-9]+ kind=4 x=[0-9]+ y=[0-9]+ w=[0-9]+ h=[0-9]+" "$SER" | sed -n "${1}p" \
        | awk '{ split($5,a,"="); split($6,b,"="); split($7,c,"="); split($8,d,"="); printf "%d,%d", 42 + a[2] + c[2]/2, 62 + b[2] + d[2]/2 }'
}
F1=$(nth_entry 1); F2=$(nth_entry 2); F3=$(nth_entry 3)
click "$F1"; keys shift-k l o
click "$F2"; keys a b c
click "$F3"; keys a b c
[ "$(last)" = "ks=1 go=0" ] && ok "name Klo + 3-char password: blocked with password reason (ks=1)" || bad "state: '$(last)'"
click "$F2"; keys d
click "$F3"; keys d
[ "$(last)" = "ks=3 go=1" ] && ok "upper case name accepted (lowered), password long enough: button on" || bad "state: '$(last)'"
click "$F2"; keys backspace backspace backspace backspace
click "$F3"; keys backspace backspace backspace backspace
[ "$(last)" = "ks=4 go=1" ] && ok "empty password allowed with warning (ks=4)" || bad "state: '$(last)'"
click "$F1"; keys backspace backspace backspace r o o t
[ "$(last)" = "ks=6 go=0" ] && ok "reserved name root blocked with own reason (ks=6)" || bad "state: '$(last)'"
bot=$(grep -aoE "installer: rect id=[0-9]+ kind=2 x=[0-9]+ y=[0-9]+ w=[0-9]+ h=[0-9]+" "$SER" | tail -1 \
    | awk '{ split($6,b,"="); split($8,d,"="); print b[2] + d[2] }')
[ -n "$bot" ] && [ "$bot" -le 700 ] && ok "install button bottom edge $bot px inside the window" || bad "button bottom edge '$bot'"
kill $QP 2>/dev/null; wait $QP 2>/dev/null
echo
echo "DELLFIX: $pass passed, $fail failed"
[ "$fail" = 0 ]
