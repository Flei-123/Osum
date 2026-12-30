#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/brand-env.sh
. tools/bootloader/lib.sh
D=$(mktemp -d)
trap 'for f in "$D"/*.pid; do [ -f "$f" ] && kill "$(cat "$f")" 2>/dev/null; done; rm -rf "$D"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
. tools/lib/stick-img.sh
STICK_IMG=${BOOTPHASE_STICK:-}
need_stick_img "$D" || exit 1
export STICK_IMG
export KERNEL=${BOOTPHASE_KERNEL:?BOOTPHASE_KERNEL=<osum.mb>}
osb_prepare "$D" || { echo "bootphase: prepare failed"; exit 1; }

run_case() {
    local name=$1 extra=$2 expect=$3
    sed "s/^\(cmdline .*\)$/\1$extra/" "$D/stick.cfg" > "$D/$name.src"
    python3 tools/bootloader/mkcfg.py "$D/$name.src" "$D/$name.cfg" --timeout 0 --logo /osboot.logo > /dev/null
    osb_with_cfg "$D" "$name" "$D/$name.cfg"
    OSB_QEMU_EXTRA="-device VGA,edid=on,xres=1280,yres=800,vgamem_mb=32" osb_start "$D" "$name" "$D/$name.base" q35 ehci
    if ! osb_wait_text "$D" "$name" "^fb: nat=" 150; then
        bad "$name: kernel did not reach the framebuffer stage"
        osb_stop "$D" "$name"
        return
    fi
    osb_wait_text "$D" "$name" "init: root=" 150
    osb_hmp "$D" "$name" "screendump $D/$name.ppm" 1
    local lines colors
    lines=$(grep -ac "^phase: " "$D/$name.txt")
    colors=$(python3 -I tools/bootphase/check.py "$D/$name.ppm")
    if [ "$expect" = on ]; then
        [ "$lines" -gt 50 ] && ok "$name: $lines phase lines on the serial port" || bad "$name: only $lines phase lines"
        grep -aq "^phase: 10\." "$D/$name.txt" && ok "$name: last stage reported" || bad "$name: last stage missing"
        grep -q "done=[1-9]" <<<"$colors" && ok "$name: green squares on screen ($colors)" || bad "$name: no green squares ($colors)"
    else
        [ "$lines" -eq 0 ] && ok "$name: counter-proof: no phase lines without the word" || bad "$name: $lines phase lines without the word"
        grep -q "done=0 current=0" <<<"$colors" && ok "$name: counter-proof: no strip without the word" || bad "$name: strip drawn without the word ($colors)"
    fi
    osb_stop "$D" "$name"
}

run_case on " bootphase" on
run_case off "" off
for variant in "boot phases on screen" "screen log, no splash" "one USB controller" "no fast boot" "cores spinning" "USB controllers off"; do
    grep -q "^entry .* (diagnose: $variant)" "$D/stick.cfg" && ok "menu entry: $variant" || bad "menu entry missing: $variant"
done
echo "bootphase: $pass ok, $fail fail"
[ "$fail" -eq 0 ]
