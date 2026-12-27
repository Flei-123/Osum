#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
#   STICK_IMG=<new stick> [OLD_STICK_IMG=<stick without the strip>] bash tools/splashdiag/run.sh
# A boot that stays on the kernel splash for 20 s (bsydiag=<ms> shortens that for the gate) shows the diagnosis strip under the spinner (serial line
# "splash: diagnosis strip") and the screen below the spinner is no longer the plain splash colour.
# Run through heavy; SPLASHDIAG_KEEP=<dir> keeps the serial logs and screendumps.
set -uo pipefail
cd "$(dirname "$0")/../.."
STICK_IMG=${STICK_IMG:?STICK_IMG = stick image built from this tree}
OLD_STICK_IMG=${OLD_STICK_IMG:-}
STICK_BPS=${STICK_BPS:-35000000}
STRIP_WAIT=${STRIP_WAIT:-120}
SHOW_WORD=${SHOW_WORD:-bsydiag=1000}
OLD_WAIT=${OLD_WAIT:-60}
TRIGGER="splash: diagnosis strip"
pass=0; fail=0
ok()  { echo "  OK    $1"; pass=$((pass+1)); }
bad() { echo "  FAIL  $1"; fail=$((fail+1)); }
OUT=$(mktemp -d); QP=
trap '[ -n "$QP" ] && kill "$QP" 2>/dev/null; [ -n "${SPLASHDIAG_KEEP:-}" ] && cp "$OUT"/*.ser "$OUT"/*.ppm "$SPLASHDIAG_KEEP"/ 2>/dev/null; rm -rf "$OUT"' EXIT

boot_stick() {
    local name=$1 img=$2
    cp --reflink=auto "$img" "$OUT/$name.img"; cp /usr/share/OVMF/OVMF_VARS_4M.fd "$OUT/$name.vars"
    mcopy -i "$OUT/$name.img@@1048576" ::/osboot.cfg "$OUT/$name.cfg"
    sed -i "0,/^cmdline .*/s//& $SHOW_WORD/" "$OUT/$name.cfg"
    mcopy -o -i "$OUT/$name.img@@1048576" "$OUT/$name.cfg" ::/osboot.cfg
    qemu-system-x86_64 -machine q35 -accel kvm -cpu host -smp 4 -m 2048 \
        -drive if=pflash,format=raw,readonly=on,file=/usr/share/OVMF/OVMF_CODE_4M.fd -drive if=pflash,format=raw,file="$OUT/$name.vars" \
        -drive "if=none,id=stick,format=raw,file=$OUT/$name.img,throttling.bps-total=$STICK_BPS" \
        -device qemu-xhci,id=xh1 -device usb-storage,bus=xh1.0,drive=stick,bootindex=0 -device usb-kbd,bus=xh1.0 \
        -device virtio-vga -serial "file:$OUT/$name.ser" -monitor "unix:$OUT/$name.mon,server,nowait" -display none -no-reboot \
        > "$OUT/$name.q" 2>&1 &
    QP=$!
}

stop_boot() { kill "$QP" 2>/dev/null; wait "$QP" 2>/dev/null; QP=; }
mon() { printf '%s\n' "$2" | timeout 10 socat -t10 - "UNIX-CONNECT:$OUT/$1.mon" 2>/dev/null | tr -d '\r'; }

wait_ser() {
    local t=0
    while [ "$t" -lt $(( $3 * 5 )) ]; do
        grep -aq -- "$2" "$OUT/$1.ser" 2>/dev/null && return 0
        kill -0 "$QP" 2>/dev/null || return 1
        sleep 0.2; t=$((t+1))
    done
    return 1
}

echo "== 1. strip appears under the kernel splash (bsydiag=1000) =="
boot_stick strip "$STICK_IMG"
if wait_ser strip "$TRIGGER" "$STRIP_WAIT"; then
    ok "strip announced on serial"
    grep -aE "^$TRIGGER, stage=[0-9]+ step=[0-9]+" "$OUT/strip.ser" > /dev/null && ok "strip names the init stage and step" || bad "strip line has no stage/step"
    mon strip "screendump $OUT/strip.ppm" > /dev/null; sleep 1
    [ -s "$OUT/strip.ppm" ] && ok "screendump taken" || bad "no screendump"
else
    bad "no strip within ${STRIP_WAIT}s"
fi
stop_boot

if [ -n "$OLD_STICK_IMG" ]; then
    echo "== 2. counter-proof: stick without the strip =="
    boot_stick old "$OLD_STICK_IMG"
    wait_ser old "$TRIGGER" "$OLD_WAIT" && bad "old stick printed the strip line" || ok "old stick never prints the strip line"
    stop_boot
fi
echo "splashdiag: $pass ok, $fail fail"
[ "$fail" -eq 0 ]
