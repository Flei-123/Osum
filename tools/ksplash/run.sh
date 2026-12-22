#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Loader to desktop in one picture: the loader's logo stays on the screen while the kernel boots, only the spinner
# moves, then the desktop replaces it. KSPLASH_KERNEL / KSPLASH_STICK reuse a built kernel or stick image;
# KSPLASH_KEEP=<dir> keeps the recorded frames, KSPLASH_ONLY="default scene diag scenediag ramback off" picks cases.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/brand-env.sh
. tools/bootloader/lib.sh
D=$(mktemp -d)
keep_frames() {
    [ -n "${KSPLASH_KEEP:-}" ] || return 0
    mkdir -p "$KSPLASH_KEEP" && cp -r "$D"/*.frames "$D"/*.txt "$KSPLASH_KEEP"/ 2>/dev/null
}
trap 'keep_frames; for f in "$D"/*.pid; do [ -f "$f" ] && kill "$(cat "$f")" 2>/dev/null; done; rm -rf "$D"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
export STICK_IMG=${KSPLASH_STICK:-}
export KERNEL=${KSPLASH_KERNEL:-}
if [ -z "$KERNEL" ]; then
    export KERNEL=$D/osum.mb
    bash tools/build-kernel.sh "$KERNEL" --stufe 0 > "$D/kernel.txt" 2>&1 || { tail -5 "$D/kernel.txt"; echo "ksplash: kernel build failed"; exit 1; }
fi
# Slows the disk so the loader animates long enough to be seen.
THROTTLE=${KSPLASH_THROTTLE:-1500000}
# Loader frame to first kernel frame; QEMU on a loaded host measures 0.3 to 1.0 s. A handoff bug reads as tens of seconds.
GAP_MAX_MS=${KSPLASH_GAP_MAX_MS:-5000}
# Longest stall of the spinner while the kernel owns it; same host-load allowance as the handover gap.
PAUSE_MAX_MS=${KSPLASH_PAUSE_MAX_MS:-5000}
# Where the loader puts the spinner, permille of the screen height (bsy= in the kernel command line).
SPINNER_PERMILLE=602
osb_prepare "$D" || { echo "ksplash: prepare failed"; exit 1; }

# Records one boot from the kernel's first line to the desktop; leaves the verdict in $D/$name.judge.
record() {
    local name=$1 anim=$2 extra=$3 secs=${4:-150}
    sed "s/^\(cmdline .*\)$/\1$extra/" "$D/stick.cfg" > "$D/$name.src"
    python3 tools/bootloader/mkcfg.py "$D/$name.src" "$D/$name.cfg" --timeout 0 --logo /osboot.logo ${anim:+--anim $anim} > /dev/null
    osb_with_cfg "$D" "$name" "$D/$name.cfg"
    OSB_DRIVE_OPTS=",throttling.bps-read=$THROTTLE" osb_start "$D" "$name" "$D/$name.base" q35 ehci
    # The kernel has printed, but its graphics stage has not run yet: the screen still is the loader's.
    if ! osb_wait_text "$D" "$name" "^firn kernel" 150; then
        bad "$name: kernel did not start"
        osb_stop "$D" "$name"
        return 1
    fi
    mkdir -p "$D/$name.frames"
    python3 tools/ksplash/check.py capture "$D/$name.mon" "$D/$name.txt" "$SPINNER_PERMILLE" "$D/$name.frames" "$secs" | sed 's/^/    /'
    osb_stop "$D" "$name"
    rm -f "$D/$name.base"
    python3 tools/ksplash/check.py judge "$D/$name.frames" > "$D/$name.judge"
    sed 's/^/    /' "$D/$name.judge"
}

wanted() {
    case " ${KSPLASH_ONLY:-$1} " in *" $1 "*) return 0 ;; esac
    return 1
}

check_direct() {
    local name=$1
    grep -q "^direct=True" "$D/$name.judge" && ok "$name: logo stays until the desktop, no wipe or black frame" || bad "$name: screen wiped or changed between loader and desktop"
    grep -aq "boot splash handed over, screen ready: 1" "$D/$name.txt" && ok "$name: handed over when the first screen reported ready" || bad "$name: handover missing or only by timeout"
}

case_default() {
    record default "" "" || return
    check_direct default
    [ "$(grep -ac "first frame, ms after the loader frame" "$D/default.txt")" = 1 ] && ok "default: the splash starts once" || bad "default: the splash started again (or never)"
    grep -q "^moving=True" "$D/default.judge" && ok "default: spinner moves on the loader picture" || bad "default: spinner frozen"
    local gap
    gap=$(grep -aoE "first frame, ms after the loader frame [0-9]+" "$D/default.txt" | head -1 | tr -dc '0-9')
    echo "    kernel first frame ${gap:-?} ms after the last loader frame (limit $GAP_MAX_MS)"
    [ -n "$gap" ] && [ "$gap" -le "$GAP_MAX_MS" ] && ok "default: first kernel frame within $GAP_MAX_MS ms" || bad "default: gap loader/kernel frame missing or too long (${gap:-?} ms)"
    local pause
    pause=$(grep -aoE "longest spinner pause ms [0-9]+" "$D/default.txt" | head -1 | tr -dc '0-9')
    echo "    longest kernel spinner pause ${pause:-?} ms (limit $PAUSE_MAX_MS)"
    [ -n "$pause" ] && [ "$pause" -le "$PAUSE_MAX_MS" ] && ok "default: spinner never pauses longer than $PAUSE_MAX_MS ms" || bad "default: spinner pause missing or too long (${pause:-?} ms)"
}

case_scene() {
    record scene mix "" || return
    check_direct scene
    grep -aq " bsk=1" "$D/scene.txt" && ! grep -aq "first frame, ms after the loader frame" "$D/scene.txt" && ok "scene: kernel keeps the loader scene and adds no second animation" || bad "scene: kernel animated over a loader scene"
}

# A stuck boot shows its stick diagnostics below the spinner; the splash stays until the desktop.
case_diag() {
    record diag "" " bsydiag=500" || return
    python3 tools/ksplash/check.py diag "$D/diag.frames" > "$D/diag.verdict"
    sed 's/^/    /' "$D/diag.verdict"
    grep -q "^diag=True" "$D/diag.verdict" && ok "diag: stick diagnostics appear and the splash stays" || bad "diag: diagnostics missing or splash wiped"
    grep -aq "boot splash handed over, screen ready: 1" "$D/diag.txt" && ok "diag: the splash lasts until the first screen" || bad "diag: handover missing or only by timeout"
}

# A kept loader scene is not animated, but a stuck boot must still show its diagnostics over it.
case_scenediag() {
    record scenediag mix " bsydiag=500" || return
    python3 tools/ksplash/check.py diag "$D/scenediag.frames" > "$D/scenediag.verdict"
    sed 's/^/    /' "$D/scenediag.verdict"
    grep -q "^diag=True" "$D/scenediag.verdict" && ok "scenediag: stick diagnostics appear over the kept loader scene" || bad "scenediag: no diagnostics over the loader scene"
}

# External back buffer (ramback, stand-in for Intel igback): flips stay withheld until handover, then present cleanly.
case_ramback() {
    record ramback "" " ramback" || return
    check_direct ramback
    grep -aq "^ramback: ok" "$D/ramback.txt" && grep -aq "ramback: presented=" "$D/ramback.txt"         && ! grep -aq "^ramback: no present" "$D/ramback.txt"         && ok "ramback: external back buffer presents after handover without watchdog fallback"         || bad "ramback: external back buffer missing, idle or fell back"
}

# Counter-proof: without the handoff word the kernel clears the screen, and the judge has to say so.
case_off() {
    # No handover happens here, so the recording runs for the whole time limit.
    record off spinner " bsy=0" 60 || return
    grep -q "^direct=False" "$D/off.judge" && ok "off: counter-proof: a cleared screen is rejected" || bad "off: counter-proof: a cleared screen was accepted"
}

wanted default && case_default
wanted scene && case_scene
wanted diag && case_diag
wanted scenediag && case_scenediag
wanted ramback && case_ramback
wanted off && case_off
echo "ksplash: $pass ok, $fail fail"
[ "$fail" -eq 0 ]
