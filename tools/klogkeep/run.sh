#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/klogkeep/run.sh -- gate "klogkeep": the kernel log of a boot must reach the disk while the system runs, so that
# `dmesg -p` has something to show after a freeze and a hard reset. The VM is killed without a shutdown; the raw image is
# searched for the segment header `# klog boot N` that klogsave writes.
# Counter-proof: a VM killed at the login screen (klogd starts at login) leaves no segment.
# Usage: STICK_IMG=<osum-usb.img> [RUN_S=40] [DISK_BUS=usb|ahci] bash tools/klogkeep/run.sh
#   DISK_BUS=ahci attaches the image as a SATA disk, the way an installed system boots.
set -uo pipefail
cd "$(dirname "$0")/../.."
HERE=$(pwd)/tools/klogkeep
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
[ -f "${STICK_IMG:-}" ] || { echo "klogkeep: STICK_IMG=<osum-usb.img> required"; exit 1; }
RUN_S=${RUN_S:-40}
DISK_BUS=${DISK_BUS:-usb}
KVM=(-accel tcg)
[ -w /dev/kvm ] && KVM=(-accel kvm -cpu host)

run_case() { # run_case <tag> <login yes|no>
    local tag=$1 login=$2 D=$T/$1
    mkdir -p "$D"
    cp -f "$STICK_IMG" "$D/stick.img"
    local off=$((2048 * 512))
    mcopy -o -i "$D/stick.img@@$off" ::/osboot.cfg "$D/l.conf" || return 1
    sed -i 's/^timeout .*/timeout 1/' "$D/l.conf"
    mcopy -o -i "$D/stick.img@@$off" "$D/l.conf" ::/osboot.cfg
    local disk=(-device usb-storage,bus=xhci.0,drive=stick,bootindex=1)
    [ "$DISK_BUS" = ahci ] && disk=(-device ich9-ahci,id=ahci -device ide-hd,bus=ahci.0,drive=stick,bootindex=1)
    qemu-system-x86_64 "${KVM[@]}" -m 2048 -smp 4 \
        -device qemu-xhci,id=xhci \
        -drive if=none,id=stick,format=raw,file="$D/stick.img"${DRIVE_OPTS:-} \
        "${disk[@]}" \
        -netdev user,id=n0 -device e1000e,netdev=n0 \
        -vga vmware -display none -no-reboot \
        -serial file:"$D/serial.txt" \
        -monitor unix:"$D/mon.sock",server,nowait >"$D/qemu.txt" 2>&1 &
    local pid=$!
    timeout 420 python3 -I "$HERE/drive.py" "$D/mon.sock" "$D/serial.txt" "$login" "$RUN_S" "${HOTKEY:-}" >"$D/py.txt" 2>&1 || true
    kill -KILL "$pid" 2>/dev/null; wait "$pid" 2>/dev/null
    [ -n "${KEEP:-}" ] && mkdir -p "$KEEP" && cp -f "$D/serial.txt" "$D/py.txt" "$KEEP/" 2>/dev/null
    return 0
}

segments() { grep -ac '# klog boot [0-9]' "$T/$1/stick.img"; }

run_case worked yes
grep -aq 'glogin: signed in as' "$T/worked/serial.txt" && ok "signed in" || bad "sign-in failed"
[ "$(segments worked)" -ge 1 ] && ok "klog segment on disk after a kill -9 ($(segments worked) header)" || bad "no klog segment on disk after ${RUN_S}s of running"
run_case idle no
[ "$(segments idle)" -eq 0 ] && ok "counter-proof: no login, no segment" || bad "counter-proof: segment without klogd"
echo "klogkeep: $pass ok, $fail fail"
[ "$fail" = 0 ]
