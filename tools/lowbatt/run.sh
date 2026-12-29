#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/lowbatt/run.sh -- low battery in a real boot: init starts powerd without anybody signing in, an ACPI battery
# (asl/battery.asl) falls to 9 % (warning) and 5 % (countdown), the machine powers itself off through ACPI S5 and the
# disk is clean afterwards. Counter-case: the adapter comes back during the countdown and the machine stays on.
#   bash tools/lowbatt/run.sh            (LOWBATT_KERNEL=<k0.img> reuses a built kernel)
# The decision logic itself (glitches, jumps, missing values) is host-tested by tools/power/run.sh.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
T=${LOWBATT_KEEP:-$(mktemp -d)}
QPID=""
trap '[ -n "$QPID" ] && kill "$QPID" 2>/dev/null; [ -n "${LOWBATT_KEEP:-}" ] || rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); echo "  OK    $1"; }
bad() { fail=$((fail+1)); echo "  FAIL  $1"; }
command -v iasl >/dev/null && command -v qemu-system-x86_64 >/dev/null && command -v socat >/dev/null \
    || { echo "  SKIP  iasl, qemu or socat missing"; exit 0; }
ACCEL=tcg; [ -w /dev/kvm ] && ACCEL=kvm

K="${LOWBATT_KERNEL:-$T/k0.img}"
if [ -z "${LOWBATT_KERNEL:-}" ]; then
    bash tools/build-kernel.sh "$K" --stufe 0 > "$T/k.txt" 2>&1 || { bad "kernel build"; tail -5 "$T/k.txt"; exit 1; }
fi
mkdir -p "$T/bin"
bash tools/sync/build.sh "$T/bin" 0 sh echo cat init powerd fsck > "$T/b.txt" 2>&1 || { bad "user programs"; tail -5 "$T/b.txt"; exit 1; }
cp tools/lowbatt/asl/battery.asl "$T/" && (cd "$T" && iasl battery.asl > iasl.txt 2>&1) || { bad "SSDT does not compile"; tail -5 "$T/iasl.txt"; exit 1; }
printf 'mark:*:once:/bin/echo marker-before-poweroff:log=/var/log/mark.log\n' > "$T/inittab"
printf 'konsole\n' > "$T/ziel"
# journal like an installed system; without it even a plain /bin/shutdown leaves one block unreferenced
bash tools/mkfsfi/mkfs.sh build "$T/base.img" 20000 --journal /bin/ /etc/ /run/ /tmp/ /proc/ /dev/ /system/ /var/ /var/log/ \
    "/bin/sh=$T/bin/sh.elf" "/bin/echo=$T/bin/echo.elf" "/bin/cat=$T/bin/cat.elf" "/bin/init=$T/bin/init.elf" \
    "/bin/powerd=$T/bin/powerd.elf" "/bin/fsck=$T/bin/fsck.elf" "/etc/inittab=$T/inittab" "/etc/ziel=$T/ziel" \
    > "$T/mkfs.txt" 2>&1 || { bad "mkfs"; tail -5 "$T/mkfs.txt"; exit 1; }

start() { # name
    cp "$T/base.img" "$T/$1.img"
    : > "$T/$1.ser"
    timeout 600 qemu-system-x86_64 -accel "$ACCEL" -kernel "$K" -m 512 -append "osum vfs nokbd acpiev" \
        -acpitable "file=$T/battery.aml" -serial "file:$T/$1.ser" -serial null -display none -no-reboot \
        -monitor "unix:$T/$1.sock,server,nowait" -drive "file=$T/$1.img,format=raw,if=ide,index=0" >/dev/null 2>&1 &
    QPID=$!
}
knob() { echo "o /b 0x2ff $2" | socat -t5 - "UNIX-CONNECT:$T/$1.sock" >/dev/null 2>&1; }
seen() { grep -qaF -- "$2" "$T/$1.ser"; }
await() { # name, text, seconds
    local i=0
    while [ $i -lt "$3" ]; do seen "$1" "$2" && return 0; kill -0 "$QPID" 2>/dev/null || break; sleep 1; i=$((i+1)); done
    seen "$1" "$2"
}
expect() { await "$1" "$2" "$3" && ok "$4" || bad "$4 -- '$2' missing"; }

descend() { # name: 15 % -> warning at 9 % -> countdown at 5 %
    start "$1"
    expect "$1" "powerd: on" 90 "$1: init started powerd with nobody signed in"
    knob "$1" 9
    expect "$1" "powerd: battery warn pct=9" 60 "$1: warning at 9 %"
    seen "$1" "battery countdown" && bad "$1: countdown before 5 %" || ok "$1: no countdown at 9 %"
    knob "$1" 5
    expect "$1" "powerd: battery countdown pct=5" 60 "$1: countdown at 5 %"
}

echo "== 1. battery runs empty =="
descend empty
t0=$SECONDS
i=0; while kill -0 "$QPID" 2>/dev/null && [ $i -lt 120 ]; do sleep 1; i=$((i+1)); done
if kill -0 "$QPID" 2>/dev/null; then
    bad "the machine did not power off"; kill "$QPID"
else
    wait "$QPID"; rc=$?
    [ "$rc" = 0 ] && ok "the machine powered itself off (S5, QEMU exit 0)" || bad "QEMU ended with $rc"
    [ $((SECONDS - t0)) -ge 45 ] && ok "not before the countdown had run" || bad "powered off after only $((SECONDS - t0)) s"
fi
QPID=""
seen empty "powerd: battery shutdown pct=5" && ok "powerd decided the shutdown" || bad "no shutdown line"
seen empty "init: herunterfahren" && ok "init stopped the services first" || bad "init did not run its shutdown"
timeout 300 qemu-system-x86_64 -accel "$ACCEL" -kernel "$K" -m 512 -append "osum vfs nokbd nosched initsh script=cat /var/log/mark.log;fsck /dev/hda;exit" \
    -serial "file:$T/after.ser" -display none -no-reboot -drive "file=$T/empty.img,format=raw,if=ide,index=0" \
    -device isa-debug-exit,iobase=0xf4,iosize=0x04 >/dev/null 2>&1
seen after "marker-before-poweroff" && ok "data written before the power-off is there" || bad "marker lost"
seen after "fsck: errors = 0" && ok "fsck: no errors" || bad "fsck reports errors"
seen after "fsck: journal_open = 0" && ok "journal closed cleanly" || bad "journal was left open"

echo "== 2. counter-case: adapter plugged in during the countdown =="
descend plugged
knob plugged 133
expect plugged "powerd: battery countdown aborted" 20 "countdown aborted by the adapter"
sleep 75
kill -0 "$QPID" 2>/dev/null && ok "the machine stays on" || bad "the machine powered off although on mains"
seen plugged "battery shutdown" && bad "a shutdown was decided on mains" || ok "no shutdown decided"
kill "$QPID" 2>/dev/null; wait "$QPID" 2>/dev/null; QPID=""

echo; echo "lowbatt: $pass ok, $fail fail"
[ "$fail" -eq 0 ]
