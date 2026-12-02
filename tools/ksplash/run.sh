#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/brand-env.sh
. tools/bootloader/lib.sh
D=$(mktemp -d)
trap '[ -n "${KSPLASH_KEEP:-}" ] && cp "$D"/*.ppm "$D"/*.txt "$KSPLASH_KEEP"/ 2>/dev/null; for f in "$D"/*.pid; do [ -f "$f" ] && kill "$(cat "$f")" 2>/dev/null; done; rm -rf "$D"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
export STICK_IMG=${KSPLASH_STICK:-/root/abbilder/lenovo-hwsnap-20261202/osum-usb.img}
export KERNEL=${KSPLASH_KERNEL:?KSPLASH_KERNEL=<osum.mb>}
THROTTLE=${KSPLASH_THROTTLE:-1500000}
osb_prepare "$D" || { echo "ksplash: prepare failed"; exit 1; }

run_case() {
    local name=$1 anim=$2 extra=$3 expect=$4
    local token="bootsplash: at"
    [ "$expect" = moving ] || token="^fb: nat="
    sed "s/^\(    cmdline: .*\)$/\1$extra/" "$D/limine.conf" > "$D/$name.limine"
    python3 tools/bootloader/mkcfg.py "$D/$name.limine" "$D/$name.cfg" --timeout 0 --logo /osboot.logo ${anim:+--anim $anim} > /dev/null
    osb_with_cfg "$D" "$name" "$D/$name.cfg"
    OSB_DRIVE_OPTS=",throttling.bps-read=$THROTTLE" osb_start "$D" "$name" "$D/$name.base" q35 ehci
    if ! osb_wait_text "$D" "$name" "$token" 150; then
        bad "$name: kernel did not reach the framebuffer stage"
        osb_stop "$D" "$name"
        return
    fi
    local i
    for i in 1 2 3 4 5; do osb_hmp "$D" "$name" "screendump $D/$name$i.ppm" 0.1; done
    local up=1
    grep -aq "bootsplash: stop" "$D/$name.txt" && up=0
    local permille
    permille=$(grep -aoE "bootsplash: at [0-9]+" "$D/$name.txt" | head -1 | tr -dc '0-9')
    [ -n "$permille" ] && ok "$name: kernel reports the splash start" || { [ "$expect" = moving ] && bad "$name: no bootsplash start line"; }
    permille=${permille:-500}
    local list="$D/${name}1.ppm,$D/${name}2.ppm,$D/${name}3.ppm,$D/${name}4.ppm,$D/${name}5.ppm"
    local out
    out=$(python3 -I tools/ksplash/check.py "$permille" ${list//,/ } 2>&1)
    echo "    $out" | head -2
    if [ "$expect" = moving ]; then
        grep -q "moving=True" <<<"$out" && ok "$name: kernel spinner moves between screendumps" || bad "$name: kernel spinner frozen"
        grep -q "clean=True" <<<"$out" && ok "$name: nothing outside the spinner box changes" || bad "$name: pixels outside the spinner box changed"
        [ "$up" = 1 ] && ok "$name: shots taken before the window manager was up" || bad "$name: window manager was already up during the shots"
    else
        grep -q "moving=True" <<<"$out" && bad "$name: counter-proof: spinner moved without the bsy word" || ok "$name: counter-proof: no kernel spinner without the bsy word"
    fi
    osb_stop "$D" "$name"
}

run_case spin spinner "" moving
run_case scene "" "" moving
run_case off spinner " bsy=0" frozen
echo "ksplash: $pass ok, $fail fail"
[ "$fail" -eq 0 ]
