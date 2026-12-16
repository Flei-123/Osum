#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
command -v qemu-system-x86_64 >/dev/null || { echo "USBFUND: skipped, no qemu"; exit 0; }
. tools/lib/tmpdir.sh
D=$(mktemp -d); osum_tmp_guard "" "$D"
. tools/lib/firnenv.sh
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
ACC=tcg; [ -w /dev/kvm ] && ACC=kvm

if [ -n "${USBFUND_KERNEL:-}" ]; then
    cp "$USBFUND_KERNEL" "$D/k.img"; ok "kernel supplied"
else
    ./tools/build-kernel.sh "$D/k.img" --stufe 0 > "$D/k.txt" 2>&1 && ok "kernel builds" || { bad "kernel"; tail -5 "$D/k.txt"; }
fi
timeout 40 qemu-system-x86_64 -accel "$ACC" -kernel "$D/k.img" -m 256 \
    -append "osum nokbd nosched noproc nofs noring3 usb" \
    -serial "file:$D/o.txt" -display none -no-reboot -nic none \
    -device qemu-xhci,id=x0 > /dev/null 2>&1
tr -cd '\11\12\15\40-\176' < "$D/o.txt" > "$D/o.clean"
line=$(grep -a 'usb: fund ok=' "$D/o.clean" | head -1)
echo "        $line"
case "$line" in
    *"ok=4 / 4"*) ok "found table: overflow, retry, retired reuse and kept driver all hold (4/4)" ;;
    *) bad "found table selftest not 4/4: '$line'" ;;
esac
echo "USBFUND: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
