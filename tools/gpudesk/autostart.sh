#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/gpudesk/autostart.sh -- the switch for the GPU compositor at sign-in.
#
#   bash tools/gpudesk/autostart.sh [image folder]     (start it through /root/jarvis/bin/heavy)
#
# One image, three boots of the same disk: without /etc/gpudesk.on nothing is started (the default, and the
# counter-proof of the third boot), a second boot sets the switch, then sign-in starts /bin/gpudesk and still brings up
# the desktop (QEMU has no i915, so the program gives up and the kernel keeps the screen). That the kernel takes the
# screen back from a compositor that dies or hangs: tools/comp/present.sh 4b and 4c.
set -uo pipefail
cd "$(dirname "$0")/../.."
D=$(mktemp -d)
. tools/lib/summary.sh; summary_begin AUTOSTART
trap 'summary_guard; [ -z "${AUTOSTART_KEEP:-}" ] || cp "$D"/off "$D"/set "$D"/on "$AUTOSTART_KEEP"/ 2>/dev/null; [ -z "${QEMU_PID:-}" ] || kill "$QEMU_PID" 2>/dev/null; rm -rf "$D"; summary_exit_status || exit 1' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
finish() { summary_emit "$pass" "$fail" 0; exit; }

IMAGE=${1:-}
if [ -z "$IMAGE" ]; then
    IMAGE=$D/image
    # gpudesk is linked dynamically; on a real system the loader comes with the Store package linuxrt, which Mesa needs.
    USBIMG_EXTRA="/lib/ld-musl-x86_64.so.1=$PWD/assets/musl/ld-musl-x86_64.so.1" bash tools/usbimg/build.sh "$IMAGE" > "$D/build.log" 2>&1 \
        || { bad "the image does not build"; tail -15 "$D/build.log"; finish; }
fi
cp "$IMAGE/root.img" "$D/disk.img"
KVM=(-accel tcg); [ -w /dev/kvm ] && KVM=(-accel kvm -cpu host)

mon() { printf '%s\n' "$1" | timeout 5 socat -t10 - "unix-connect:$D/mon" > /dev/null 2>&1; }

sign_in() { # types the initial password of the test image, one key once the guest had time for the last
    local key
    for key in s t a r t k e n n w o r t ret; do
        mon "sendkey $key"
        timeout 0.4 tail -f /dev/null --pid="$QEMU_PID"
    done
}

boot() { # boot <serial log> <kernel words>; signs in when asked, ends once the desktop is up
    local typed="" tick
    timeout 240 qemu-system-x86_64 "${KVM[@]}" -m 512 -kernel "$IMAGE/osum.mb" -append "$2" \
        -serial "file:$1" -display none -no-reboot -device VGA,edid=on,xres=1024,yres=768,vgamem_mb=32 \
        -monitor "unix:$D/mon,server,nowait" -drive "file=$D/disk.img,format=raw,if=ide,index=0" > /dev/null 2>&1 &
    QEMU_PID=$!
    for ((tick = 0; tick < 200; tick++)); do
        kill -0 "$QEMU_PID" 2>/dev/null || break
        grep -qa 'glogin: guard pid=' "$1" 2>/dev/null && break
        if [ -z "$typed" ] && grep -qa 'glogin: ready' "$1" 2>/dev/null; then
            typed=1
            sign_in
        fi
        timeout 1 tail -f /dev/null --pid="$QEMU_PID"
    done
    timeout 10 tail -f /dev/null --pid="$QEMU_PID" # later lines arrive and the disk cache is written back
    kill "$QEMU_PID" 2>/dev/null
    wait "$QEMU_PID" 2>/dev/null
    QEMU_PID=""
}
DESKTOP="gfx fbres=1024x768 wm wig desk wmshell wmdauer herz anmeldung nosched noproc nofs lang=en"

boot "$D/off" "$DESKTOP"
grep -aq 'glogin: desktop pid=' "$D/off" && ok "switch off: sign-in reaches the desktop" || bad "switch off: no desktop"
grep -aq 'gpudesk' "$D/off" && bad "switch off: gpudesk was started" || ok "switch off (the default): gpudesk is not started"

# `wigapp` runs as root inside the desktop boot: the only root command the full image takes from the command line
boot "$D/set" "$DESKTOP wigapp=/bin/touch,/etc/gpudesk.on"
boot "$D/on" "$DESKTOP"
if grep -aqE 'glogin: gpudesk pid=[0-9]+' "$D/on"; then
    ok "switch on: sign-in starts /bin/gpudesk"
else
    bad "switch on: gpudesk was not started"
    grep -a 'gpudesk' "$D/set" "$D/on" | head -8
    tail -8 "$D/set"
fi
grep -aq 'glogin: desktop pid=' "$D/on" && ok "switch on, no usable GPU: the desktop still comes up" || bad "switch on: no desktop"
grep -a '^gpudesk:\|glogin: gpudesk' "$D/on" | sed 's/^/        /' | head -5
finish
