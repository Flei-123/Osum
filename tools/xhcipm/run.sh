#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/xhcipm/run.sh -- gate "xhcipm": xHCI runtime D3 (opt-in word xhcirpm, kernel/usb/usb/xhcipm.fi).
#   /root/jarvis/bin/heavy bash tools/xhcipm/run.sh      (XHCIPM_IMG=<kernel image> skips the kernel build)
# Desktop boot with qemu-xhci and no USB device (klog WARN lines reach the serial log, INFO ones do not).
# Runs: (1) word on: the idle controller is parked, or refused without a PCI PM capability and left in D0;
# (1b) test word xhcisimpm: park + probe wake without the D3 writes (QEMU's xHCI has no PM capability);
# (2) control without the word: no `xhci pm` line at all. NOT checked: that the keyboard enumerates after the
# wake (the serial log carries WARN lines only); the run shows that the wake path (D0, usbhot.reinit) finishes
# without a kernel exception.
set -uo pipefail
cd "$(dirname "$0")/../.."
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
has() { grep -qaF -- "$2" "$1" && ok "$3" || bad "$3 -- '$2' missing"; }
hasnot() { grep -qaF -- "$2" "$1" && bad "$3 -- '$2' is there" || ok "$3"; }
D=$(mktemp -d)
trap 'rm -rf "$D"; [ -z "${QPID:-}" ] || kill "$QPID" 2>/dev/null' EXIT
export FIRNLIB="$PWD/lib"
. tools/lib/firnenv.sh
. tools/lib/qemu.sh
finish() { echo "XHCIPM: $pass passed, $fail failed"; [ "$fail" -eq 0 ]; exit $?; }

mkdir -p "$D/bin"
bash tools/sync/build.sh "$D/bin" 0 sh sleep echo > "$D/b.txt" 2>&1 && ok "programs build" || { bad "programs"; head -5 "$D/b.txt"; finish; }
if [ -n "${XHCIPM_IMG:-}" ]; then IMG=$XHCIPM_IMG; else
    IMG="$D/k0.img"
    ./tools/build-kernel.sh "$IMG" > "$D/k.txt" 2>&1 && ok "kernel builds" || { bad "kernel"; tail -5 "$D/k.txt"; finish; }
fi
printf 'echo ==START==\nsleep 55\necho ==END==\n' > "$D/s.sh"
bash tools/mkfsfi/mkfs.sh build "$D/d.img" 20000 /lib/ \
    "/lib/mono.ttf=assets/osum-mono.ttf" "/lib/sans.ttf=assets/osum-sans.ttf" \
    /bin/ /t/ /tmp/ /proc/ /dev/ /system/ /etc/ /var/ \
    "/bin/sh=$D/bin/sh.elf" "/bin/sleep=$D/bin/sleep.elf" "/bin/echo=$D/bin/echo.elf" "/t/s.sh=$D/s.sh" > "$D/mkfs.txt" 2>&1 || tail -3 "$D/mkfs.txt"

run() { # name words plan
    local name=$1 words=$2 plan=$3
    cp "$D/d.img" "$D/d-$name.img"
    printf '%s' "$plan" > "$D/plan-$name.txt"
    timeout 120 $QEMU_X86 -smp 2 -kernel "$IMG" -m 512 \
        -append "osum vfs bus gfx wm wig desk wmshell wmdauer wigapp=/bin/sh,/t/s.sh wighalt=60 r3alle nokbd usb $words" \
        -serial "file:$D/o-$name.txt" -display none -no-reboot -vga std \
        -drive "file=$D/d-$name.img,format=raw,if=ide,index=0" -device qemu-xhci,id=x0 \
        -monitor "unix:$D/$name.mon,server,nowait" \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 >/dev/null 2>&1 &
    QPID=$!
    python3 -I tools/hotplug/monitor.py "$D/$name.mon" "$D/o-$name.txt" "$D/plan-$name.txt" > "$D/mon-$name.txt" 2>&1
    echo "$name: monitor rc=$? $(tail -2 "$D/mon-$name.txt" | tr '\n' ' ')"
    kill "$QPID" 2>/dev/null; wait "$QPID" 2>/dev/null; QPID=
    tr -cd '\11\12\15\40-\176' < "$D/o-$name.txt" > "$D/$name.txt"
}

echo "== 1. word xhcirpm: idle controller parked or refused =="
run on xhcirpm $'aufzeile usb: devices=\naufzeile xhci pm: \nmonitor device_add usb-kbd,id=k1\nwarte 25\n'
if grep -aq 'xhci pm: no PCI PM capability' "$D/on.txt"; then
    ok "QEMU xHCI has no PCI PM capability: controller left in D0 (safe fallback)"
    hasnot "$D/on.txt" "xhci pm: controller parked" "no park without the capability"
else
    has "$D/on.txt" "xhci pm: controller parked" "idle controller halted and parked in D3hot"
    has "$D/on.txt" "xhci pm: controller woken" "plugging a keyboard woke the parked controller"
fi

echo "== 1b. word xhcisimpm: park and wake without the D3 writes (QEMU has no PM capability) =="
run sim xhcisimpm $'aufzeile usb: devices=\naufzeile xhci pm: controller parked\nmonitor device_add usb-kbd,id=k1\naufzeile xhci pm: controller woken\nwarte 8\n'
has "$D/sim.txt" "xhci pm: controller parked" "idle controller halted and parked (simulated D3)"
has "$D/sim.txt" "xhci pm: controller woken" "probe wake after the keyboard was plugged in"
hasnot "$D/sim.txt" "EXCEPTION" "park, wake and re-initialization raised no kernel exception"
grep -aiE 'xhci pm|usb hot|usb: new|usb: attach|keyboard|enumerat' "$D/sim.txt" | tail -8

echo "== 2. control without the word =="
run off "" $'aufzeile usb: devices=\nwarte 12\nmonitor device_add usb-kbd,id=k1\nwarte 15\n'
hasnot "$D/off.txt" "xhci pm:" "no runtime PM line without the word"
grep -aiE 'xhci pm|usb hot|usb: new|usb: attach|keyboard|enumerat' "$D/off.txt" | tail -8
finish
