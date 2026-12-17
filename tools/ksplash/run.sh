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
HANDOFF_SHIFT=60
GAP_MAX_MS=${KSPLASH_GAP_MAX_MS:-1000}
osb_prepare "$D" || { echo "ksplash: prepare failed"; exit 1; }

# One continuous animation: the first kernel frame continues the loader's ring (same box, same dots),
# touches nothing else (no clear, no layout jump) and follows the loader frame within GAP_MAX_MS.
check_handoff() {
    local name=$1 permille=$2 have=$3 gap
    if [ "$have" != 1 ]; then
        bad "$name: no loader frame captured before the kernel took over"
        return
    fi
    python3 -I tools/ksplash/check.py layout "$permille" "$D/${name}L.ppm" "$D/${name}1.ppm" | head -2
    python3 -I tools/ksplash/check.py layout "$permille" "$D/${name}L.ppm" "$D/${name}1.ppm" | grep -q "layout=True" && ok "$name: kernel frame continues the loader ring, no clear or jump" || bad "$name: layout jump or clear between loader and kernel frame"
    python3 -I tools/ksplash/check.py layout $((permille + HANDOFF_SHIFT)) "$D/${name}L.ppm" "$D/${name}1.ppm" | grep -q "layout=True" && bad "$name: counter-proof: shifted box accepted as the same layout" || ok "$name: counter-proof: shifted box rejected"
    gap=$(grep -aoE "first frame, ms after the loader frame [0-9]+" "$D/$name.txt" | head -1 | tr -dc '0-9')
    echo "    kernel first frame ${gap:-?} ms after the last loader frame (limit $GAP_MAX_MS)"
    [ -n "$gap" ] && [ "$gap" -le "$GAP_MAX_MS" ] && ok "$name: first kernel frame within $GAP_MAX_MS ms of the loader frame" || bad "$name: gap loader/kernel frame missing or too long (${gap:-?} ms)"
}

run_case() {
    local name=$1 anim=$2 extra=$3 expect=$4
    case " ${KSPLASH_ONLY:-$name} " in *" $name "*) ;; *) return ;; esac
    local token="^fb: boot splash keeps screen at"
    [ "$expect" = moving ] || token="^fb: nat="
    sed "s/^\(cmdline .*\)$/\1$extra/" "$D/stick.cfg" > "$D/$name.src"
    python3 tools/bootloader/mkcfg.py "$D/$name.src" "$D/$name.cfg" --timeout 0 --logo /osboot.logo ${anim:+--anim $anim} > /dev/null
    osb_with_cfg "$D" "$name" "$D/$name.cfg"
    OSB_DRIVE_OPTS=",throttling.bps-read=$THROTTLE" osb_start "$D" "$name" "$D/$name.base" q35 ehci
    # The loader prints its frame count right before it hands over; the screen still shows its last frame.
    local have_loader_shot=0
    if osb_wait_text "$D" "$name" "osboot: frames" 150; then
        osb_hmp "$D" "$name" "screendump $D/${name}L.ppm" 0.1
        grep -aq "^fb: boot splash keeps" "$D/$name.txt" || have_loader_shot=1
    fi
    if ! osb_wait_text "$D" "$name" "$token" 150; then
        bad "$name: kernel did not reach the framebuffer stage"
        osb_stop "$D" "$name"
        return
    fi
    local i
    for i in 1 2 3 4 5; do osb_hmp "$D" "$name" "screendump $D/$name$i.ppm" 0.1; done
    local permille
    permille=$(grep -aoE "^fb: boot splash keeps screen at [0-9]+" "$D/$name.txt" | head -1 | tr -dc '0-9')
    [ -n "$permille" ] && ok "$name: kernel keeps the loader screen for the splash" || { [ "$expect" = moving ] && bad "$name: no bootsplash start line"; }
    permille=${permille:-500}
    local list="$D/${name}1.ppm,$D/${name}2.ppm,$D/${name}3.ppm,$D/${name}4.ppm,$D/${name}5.ppm"
    local out
    out=$(python3 -I tools/ksplash/check.py "$permille" ${list//,/ } 2>&1)
    echo "    $out" | head -2
    if [ "$expect" = moving ]; then
        grep -q "moving=True" <<<"$out" && ok "$name: kernel spinner moves between screendumps" || bad "$name: kernel spinner frozen"
        grep -q "clean=True" <<<"$out" && ok "$name: nothing outside the spinner box changes" || bad "$name: pixels outside the spinner box changed"
        check_handoff "$name" "$permille" "$have_loader_shot"
    elif [ "$expect" = kept ]; then
        # The picture changes later when the desktop appears, so judge the handoff words, not the pixels.
        grep -aq " bsk=1" "$D/$name.txt" && ! grep -aq " bsc=" "$D/$name.txt" && ok "$name: loader scene is kept, no spinner position handed over" || bad "$name: scene handoff words wrong"
        grep -aq "first frame, ms after the loader frame" "$D/$name.txt" && bad "$name: kernel animated over a loader scene" || ok "$name: kernel adds no second animation over a loader scene"
    else
        grep -q "moving=True" <<<"$out" && bad "$name: counter-proof: spinner moved without the bsy word" || ok "$name: counter-proof: no kernel spinner without the bsy word"
    fi
    osb_stop "$D" "$name"
}

run_case spin spinner "" moving
run_case default "" "" moving
run_case scene mix "" kept
run_case off spinner " bsy=0" frozen
echo "ksplash: $pass ok, $fail fail"
[ "$fail" -eq 0 ]
