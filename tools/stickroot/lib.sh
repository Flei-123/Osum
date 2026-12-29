#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
#   Shared QEMU/OVMF stick harness: sourced by tools/stickroot/run.sh and tools/bootroot/run.sh. Builds STICK_IMG from this tree when unset.
RETURN_SECS=${RETURN_SECS:-12}
BOOT_SECS=${BOOT_SECS:-150}
OVMF_CODE=/usr/share/OVMF/OVMF_CODE_4M.fd
OVMF_VARS=/usr/share/OVMF/OVMF_VARS_4M.fd
ESP_OFFSET=1048576
ROOT_START_SECTOR=145408
for tool in qemu-system-x86_64 socat sgdisk mcopy tesseract python3; do
    command -v "$tool" >/dev/null 2>&1 || { echo "stick gate: skipped, $tool missing"; exit 0; }
done
pass=0; fail=0
ok()  { echo "  OK    $1"; pass=$((pass+1)); }
bad() { echo "  FAIL  $1"; fail=$((fail+1)); }
D=$(mktemp -d)
QP=
trap 'kill $QP 2>/dev/null; rm -rf "$D"' EXIT
. tools/lib/stick-img.sh
need_stick_img "$D" || exit 1
KVM=(); [ -w /dev/kvm ] && KVM=(-accel kvm -cpu host)

use_case() { case " $CASES " in *" $1 "*) return 0;; esac; return 1; }
mon() { printf '%s\n' "$1" | timeout 10 socat -t10 - "UNIX-CONNECT:$D/mon" >> "$D/mon.log" 2>&1; }

wait_line() { # pattern seconds
    local t=0
    while [ "$t" -lt $(( $2 * 10 )) ]; do
        grep -aq "$1" "$D/ser.txt" 2>/dev/null && return 0
        kill -0 "$QP" 2>/dev/null || return 1
        sleep 0.1; t=$((t+1))
    done
    return 1
}

boot() { # name image mode extra-qemu-args...
    local name=$1 img=$2 mode=$3; shift 3
    rm -f "$D/ser.txt" "$D/mon" "$D/mon.log"
    cp --reflink=auto "$img" "$D/stick.img"
    cp "$OVMF_VARS" "$D/vars.fd"
    qemu-system-x86_64 -machine q35 "${KVM[@]}" -smp 4 -m 2048 \
        -drive "if=pflash,format=raw,readonly=on,file=$OVMF_CODE" -drive "if=pflash,format=raw,file=$D/vars.fd" \
        -blockdev "driver=file,node-name=stickfile,filename=$D/stick.img" -blockdev "driver=raw,node-name=stick,file=stickfile" \
        -device qemu-xhci,id=xh1 -device usb-storage,id=stickdev,bus=xh1.0,drive=stick,bootindex=0 \
        -device usb-kbd,bus=xh1.0 -device virtio-vga "$@" \
        -serial "file:$D/ser.txt" -monitor "unix:$D/mon,server,nowait" -display none -no-reboot > "$D/q.log" 2>&1 &
    QP=$!
    case $mode in
    late)
        if wait_line '^mod: ' 90; then
            mon "device_del stickdev"
            sleep "$RETURN_SECS"
            mon "device_add usb-storage,id=stickdev,bus=xh1.0,drive=stick"
        else
            echo "  (no kernel line seen)"
        fi ;;
    gone)
        wait_line '^mod: ' 90 && mon "device_del stickdev" ;;
    esac
    wait_line 'osum: mount=' "$BOOT_SECS"
    sleep 3
    echo "== $name: $(grep -a 'rootsel: ' "$D/ser.txt" | tr '\n' '|' | cut -c1-600)"
}

stop() {
    if [ -n "${SAVE_DIR:-}" ]; then
        cp "$D/ser.txt" "$SAVE_DIR/$1-ser.txt"; cp "$D/mon.log" "$SAVE_DIR/$1-mon.txt" 2>/dev/null
    fi
    mon "quit"; sleep 1; kill $QP 2>/dev/null; wait $QP 2>/dev/null; QP=
}
mounted() { grep -aq 'osum: mount=1' "$D/ser.txt"; }
saw() { grep -aq "$1" "$D/ser.txt"; }
