#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/devmodel/run.sh -- do Linux programs find devices as on Linux?
#
#   /root/jarvis/bin/heavy bash tools/devmodel/run.sh [KERNEL_IMG]
#
# One boot with the host's glibc, libudev.so.1 and libSDL2: enumeration, uinput gamepad (SDL), who may open which
# input node, hidraw on a USB tablet, and a USB keyboard plugged and pulled through the QEMU monitor. required.txt lists the checks that must
# PASS; the source checks keep the hand-written sysfs entries from coming back. KEEP=1 keeps the serial log.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
firnenv_need_firnc1
. tools/lib/kernelbase.sh
export OSUM_KERNEL_BASE=${OSUM_KERNEL_BASE-$OSUM_PRODUCT_KERNEL_BASE}
export FIRNLIB="$PWD/lib"
HERE=tools/devmodel
D=${DEVMODEL_OUT:-$(mktemp -d)}
mkdir -p "$D/bin" "$D/lib"
cleanup() { [ -n "${KEEP:-}" ] || rm -rf "$D"; summary_guard; summary_exit_status || exit 1; }
trap cleanup EXIT
. tools/lib/summary.sh; summary_begin DEVMODEL
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$*"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$*"; }
skip() { summary_note "skipped, $1"; exit 0; }
. tools/lib/qemu.sh
command -v "${QEMU_X86%% *}" >/dev/null || skip "no qemu"
QEMU=$QEMU_X86 KVM=() # read by boot() of tools/unterbau/image.sh

UDEV_LIB=/usr/lib/x86_64-linux-gnu/libudev.so.1
SDL_LIB=/usr/lib/x86_64-linux-gnu/libSDL2-2.0.so.0
MUSL_LDSO=$(readlink -f /lib/ld-musl-x86_64.so.1 2>/dev/null)
{ [ -r "$UDEV_LIB" ] && [ -r "$SDL_LIB" ] && [ -r "$MUSL_LDSO" ]; } || skip "host libraries missing"

echo "== 1. one registry: no hand-written class entries =="
[ ! -e kernel/fs/procfs/pfsysdrm.fi ] && ok "no separate drm sysfs module" || bad "kernel/fs/procfs/pfsysdrm.fi is back"
! grep -q '^sfs/class' kernel/fs/procfs/sysreg.txt && ok "no static /sys/class rows" || bad "sysreg.txt declares /sys/class entries by hand"

echo "== 2. build =="
. tools/unterbau/image.sh
KIMG=${1:-}
if [ -z "$KIMG" ]; then
    build_kernel . "$D/k.mb" || { tail -20 "$D/k.mb.log"; exit 1; }
    KIMG="$D/k.mb"
fi
gcc -O1 -Wall -o "$D/bin/t_devices" "$HERE/t_devices.c" "$UDEV_LIB" "$SDL_LIB" || { echo "DEVMODEL: t_devices does not build"; exit 1; }
LDREAL=$MUSL_LDSO
EXTRA_SPEC="/lib64/ /usr/lib/x86_64-linux-gnu/"
# only the files: the directory entries of the helper repeat some of the base image
for entry in $(python3 -I tools/linuxapps/glibcspec.py "bin:$D/bin/t_devices"); do
    case "$entry" in *=*) EXTRA_SPEC="$EXTRA_SPEC $entry" ;; esac
done
UB_BLOCKS=${UB_BLOCKS:-196608} build_image . "$D" || { tail -5 "$D/mkfs.txt"; exit 1; }

echo "== 3. boot =="
cat > "$D/plan" <<'PLAN'
aufzeile devices.hidraw_waiting
warte 1
monitor mouse_button 1
warte 1
monitor mouse_button 0
aufzeile devices.usb_waiting
monitor device_add usb-kbd,id=plugged,bus=x0.0
aufzeile devices.usb_listed
monitor device_del plugged
PLAN
# nethotwait: without a desktop loop this word lets the kernel's wait loop service USB hot plug
SMP=${SMP:-4} TMO=${TMO:-240} UB_MEM=${UB_MEM:-1024} KARGS="usb nethotwait smpfrueh" \
    NETARGS="-device qemu-xhci,id=x0 -device usb-tablet,bus=x0.0 -monitor unix:$D/mon,server,nowait" \
    boot "$KIMG" "$D/disk.img" t_devices "$D/serial.txt" &
QPID=$!
python3 -I tools/hotplug/monitor.py "$D/mon" "$D/serial.txt" "$D/plan" > "$D/monitor.txt" 2>&1
wait "$QPID"
tr -cd '\11\12\40-\176' < "$D/serial.txt" > "$D/serial.clean"

echo "== 4. checks =="
for name in $(grep -v '^#' "$HERE/required.txt"); do
    line=$(grep -m1 -o "T devices\.$name \(PASS\|FAIL\).*" "$D/serial.clean")
    case "$line" in
        "T devices.$name PASS"*) ok "$line" ;;
        *) bad "$name ${line:-no line (hang or crash)}" ;;
    esac
done
grep -q 'panic\|#PF\|#GP\|#UD' "$D/serial.clean" && bad "panic or exception in the serial log" || ok "no panic"
if [ "$fail" != 0 ]; then tail -40 "$D/serial.clean"; cat "$D/monitor.txt"; fi
summary_emit "$pass" "$fail"
