#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
#   STICK_IMG=<stick built from this tree> bash tools/stepwatch/run.sh
# Boots the stick with probe words and checks the init step watchdog:
#   1. no probe word: boot reaches login, no step is skipped
#   2. stepspin: the probe step spins forever, is skipped after its limit, boot reaches login
#   3. subspin: a guarded sub-step inside the root step spins, is skipped, boot reaches login
#   4. counter-proof stepspin nostepwatch: nothing is skipped and the boot never reaches login
# Run through heavy; STEPWATCH_KEEP=<dir> keeps the serial logs.
set -uo pipefail
cd "$(dirname "$0")/../.."
STICK_IMG=${STICK_IMG:?STICK_IMG = stick image built from this tree}
SKIP_WAIT=${SKIP_WAIT:-150}
LOGIN_WAIT=${LOGIN_WAIT:-90}
STUCK_WAIT=${STUCK_WAIT:-110}
LOGIN_LINE="glogin: ready"
SKIP_LINE="init: step skip"
pass=0; fail=0
ok()  { echo "  OK    $1"; pass=$((pass+1)); }
bad() { echo "  FAIL  $1"; fail=$((fail+1)); }
OUT=$(mktemp -d); QP=
trap '[ -n "$QP" ] && kill "$QP" 2>/dev/null; [ -n "${STEPWATCH_KEEP:-}" ] && cp "$OUT"/*.ser "$STEPWATCH_KEEP"/ 2>/dev/null; rm -rf "$OUT"' EXIT

boot_stick() {
    local name=$1 words=$2
    cp --reflink=auto "$STICK_IMG" "$OUT/$name.img"; cp /usr/share/OVMF/OVMF_VARS_4M.fd "$OUT/$name.vars"
    mcopy -i "$OUT/$name.img@@1048576" ::/osboot.cfg "$OUT/$name.cfg"
    sed -i "0,/^cmdline .*/s//& $words/" "$OUT/$name.cfg"
    mcopy -o -i "$OUT/$name.img@@1048576" "$OUT/$name.cfg" ::/osboot.cfg
    qemu-system-x86_64 -machine q35 -accel kvm -cpu host -smp 4 -m 2048 \
        -drive if=pflash,format=raw,readonly=on,file=/usr/share/OVMF/OVMF_CODE_4M.fd -drive if=pflash,format=raw,file="$OUT/$name.vars" \
        -drive "if=none,id=stick,format=raw,file=$OUT/$name.img" \
        -device qemu-xhci,id=xh1 -device usb-storage,bus=xh1.0,drive=stick,bootindex=0 -device usb-kbd,bus=xh1.0 \
        -device virtio-vga -serial "file:$OUT/$name.ser" -display none -no-reboot \
        > "$OUT/$name.q" 2>&1 &
    QP=$!
}

stop_boot() { kill "$QP" 2>/dev/null; wait "$QP" 2>/dev/null; QP=; }

wait_ser() {
    local t=0
    while [ "$t" -lt $(( $3 * 5 )) ]; do
        grep -aq -- "$2" "$OUT/$1.ser" 2>/dev/null && return 0
        kill -0 "$QP" 2>/dev/null || return 1
        sleep 0.2; t=$((t+1))
    done
    return 1
}

skip_case() {
    local name=$1 words=$2 expect=$3
    boot_stick "$name" "$words"
    if wait_ser "$name" "$SKIP_LINE $expect" "$SKIP_WAIT"; then ok "$name: skip line '$SKIP_LINE $expect'"; else bad "$name: no skip line '$SKIP_LINE $expect'"; fi
    if wait_ser "$name" "$LOGIN_LINE" "$LOGIN_WAIT"; then ok "$name: boot reaches login after the skip"; else bad "$name: no login after the skip"; fi
    stop_boot
}

echo "== 1. plain boot: no skip =="
boot_stick plain ""
wait_ser plain "$LOGIN_LINE" "$LOGIN_WAIT" && ok "plain boot reaches login" || bad "plain boot never reached login"
grep -aq -- "$SKIP_LINE" "$OUT/plain.ser" && bad "plain boot skipped a step" || ok "plain boot skips nothing"
stop_boot

echo "== 2. spinning root-stage step (stepspin) =="
skip_case spin "stepspin bsydiag=2000" "8/0 "

echo "== 3. spinning sub-step (subspin) =="
skip_case subspin "subspin bsydiag=2000" "8/101 "
grep -aq "splash: strip depth=2" "$OUT/subspin.ser" && ok "strip names the nested level" || bad "strip never showed depth 2"

echo "== 4. counter-proof: watchdog off =="
boot_stick off "stepspin nostepwatch"
wait_ser off "$LOGIN_LINE" "$STUCK_WAIT" && bad "boot reached login with the watchdog off" || ok "boot stays stuck with the watchdog off"
grep -aq -- "$SKIP_LINE" "$OUT/off.ser" && bad "watchdog off still skipped" || ok "watchdog off skips nothing"
stop_boot

echo "stepwatch: $pass ok, $fail fail"
[ "$fail" -eq 0 ]
