#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Boots the built stick image (not a test image) in QEMU, logs in and starts apps from the start menu.
# Sourced by tools/stdapps/run.sh. Needs socat, qemu and KVM (TCG is too slow for the login screen).
OPEN_WAIT_S=25      # apps open slowly while the server is busy; a short wait misses the window
BOOT_WAIT_S=240

# stick_boot_and_drive <stick.img> <out dir> <script>: boots, logs in, photographs 00-base.ppm, then runs the drive.py
# lines of <script>; photos land in <out dir>/<name>.ppm, the guest console in <out dir>/serial.txt.
stick_boot_and_drive() {
    local stick=$1 out=$2 body=$3 pid
    [ -w /dev/kvm ] || { echo "stick boot: no KVM"; return 1; }
    . tools/usbimg/testaccount.conf
    mkdir -p "$out"; cp -f "$stick" "$out/stick.img"
    qemu-system-x86_64 -accel kvm -cpu host -m 2048 -smp 4 -device qemu-xhci,id=xhci \
        -drive if=none,id=stick,format=raw,file="$out/stick.img" \
        -device usb-storage,bus=xhci.0,drive=stick,bootindex=1 -device usb-kbd,bus=xhci.0 -device usb-mouse,bus=xhci.0 \
        -netdev user,id=n0 -device e1000e,netdev=n0 -vga vmware -display none -no-reboot \
        -serial file:"$out/serial.txt" -monitor unix:"$out/mon.sock",server,nowait > "$out/qemu.txt" 2>&1 &
    pid=$!
    for _ in $(seq "$BOOT_WAIT_S"); do grep -aq 'glogin: ready' "$out/serial.txt" 2> /dev/null && break; sleep 1; done
    { printf 'warte 5\ntippe %s\ntaste ret\nwarte 20\nfoto 00-base\n' "$TEST_USER_PW"; cat "$body"; } > "$out/script.txt"
    python3 -u tools/design/drive.py "$out/mon.sock" "$out/serial.txt" "$out" "$out/script.txt"
    kill "$pid" 2> /dev/null; wait "$pid" 2> /dev/null
}

# Esc before the photo closes a menu that stays open when the search finds nothing (the counter-proof must see no window).
# stdapps_boot_and_open <stick.img> <out dir> "<kw> <kw> ..."  -> <out dir>/<kw>.ppm after each start; 00-base.ppm before
stdapps_boot_and_open() {
    local stick=$1 out=$2 keywords=$3 kw
    mkdir -p "$out"
    : > "$out/open.txt"
    for kw in $keywords; do
        printf 'taste meta_l\nwarte 5\ntippe %s\nwarte 3\ntaste ret\nwarte %s\ntaste esc\nwarte 2\nfoto %s\n' "$kw" "$OPEN_WAIT_S" "$kw" >> "$out/open.txt"
    done
    stick_boot_and_drive "$stick" "$out" "$out/open.txt"
}
