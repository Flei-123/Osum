#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/sam/ovmf.sh -- Surface Laptop 4 ACPI under UEFI: boot a stick image with OVMF, the real SL4 SsdtSurf
# table (MSHW0084) injected with -acpitable, much RAM so the firmware puts the tables high, and print the
# sam:/input: boot lines.
#
# Usage: bash tools/sam/ovmf.sh <stick.img> [mem] [extra boot words via SAM_WORDS]
set -uo pipefail
cd "$(dirname "$0")/../.."
IMG=${1:?stick image}
MEM=${2:-8G}
OVMF_CODE=/usr/share/OVMF/OVMF_CODE_4M.fd
OVMF_VARS=/usr/share/OVMF/OVMF_VARS_4M.fd
D=$(mktemp -d)
trap 'kill $(jobs -p) 2>/dev/null; rm -rf "$D"' EXIT
iasl -p "$D/ssdt" tools/sam/sl4-ssdtsurf.dsl > "$D/iasl.txt" 2>&1 || { tail -5 "$D/iasl.txt"; exit 1; }
cp "$OVMF_VARS" "$D/vars.fd"
cp "$IMG" "$D/disk.img"
timeout "${SAM_TIMEOUT:-120}" qemu-system-x86_64 -machine "${SAM_MACHINE:-q35}" -accel kvm -smp 2 -m "$MEM" \
    -drive "if=pflash,format=raw,readonly=on,file=$OVMF_CODE" -drive "if=pflash,format=raw,file=$D/vars.fd" \
    -acpitable "file=$D/ssdt.aml" \
    -device qemu-xhci -drive "if=none,id=stick,format=raw,file=$D/disk.img" -device usb-storage,drive=stick \
    -serial "file:$D/serial.txt" -display none -no-reboot >/dev/null 2>&1 &
QPID=$!
w=0
while [ $w -lt "${SAM_TIMEOUT:-120}" ] && kill -0 "$QPID" 2>/dev/null; do
    grep -qa "input: san\|input: sam" "$D/serial.txt" 2>/dev/null && sleep 3 && break
    sleep 1; w=$((w+1))
done
kill "$QPID" 2>/dev/null
wait "$QPID" 2>/dev/null
tr -cd '\11\12\15\40-\176' < "$D/serial.txt" > "$D/klar.txt"
[ -n "${SAM_KEEP:-}" ] && cp "$D/klar.txt" "$SAM_KEEP"
grep -a "^sam\|^input: s\|acpi\|^aml: \|samdiag" "$D/klar.txt" | head -${SAM_LINES:-60}
