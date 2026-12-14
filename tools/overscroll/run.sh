#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/overscroll/run.sh -- host gate for r1302 fuiscene sub-pixel scroll & bouncy overscroll.
#
# Measures:
#   1. Sub-pixel viewport_drag precision, top/bottom rubber band, immediate spring release on SCROLL_END,
#      and discrete mouse wheel overscroll via fuiwirt.host_set_overscroll.
#   2. Static wiring check in kernel/user/fuiscene/{fsctl,fsrun}.fi.
#   3. Counter-proof mutants: disabling host_set_overscroll and disabling SCROLL_END immediate release
#      must each turn the oracle RED.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh

T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
pass=0
fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }

"$FIRNC" tools/overscroll/oracle.fi -o "$T/oracle" 2>"$T/build.err" \
    && ok "overscroll oracle compiles" \
    || { bad "overscroll oracle failed to compile"; tail -20 "$T/build.err"; exit 1; }

"$T/oracle" >"$T/out.txt" 2>&1
nok=$(grep -c '^OK ' "$T/out.txt")
nbad=$(grep -c '^FAIL ' "$T/out.txt")
sed -n 's/^FAIL /  FAIL  oracle: /p' "$T/out.txt"
[ "$nbad" = 0 ] && ok "oracle: 0 FAIL lines" || bad "oracle: $nbad FAIL lines"
[ "$nok" -ge 9 ] && ok "oracle: $nok promises OK (>= 9)" || bad "oracle: only $nok OK"
pass=$((pass + nok))

# Static wiring checks in kernel/user/fuiscene
grep -q 'fuiwirt.host_set_overscroll(fscore.wirt(), false)' kernel/user/fuiscene/fsrun.fi \
    && ok "fsrun.fi keeps the discrete wheel bounce-free" || bad "fsrun.fi lets the wheel bounce"
grep -q 'viewport.viewport_set_wheel_overscroll(pane_vp(slot), true)' kernel/user/fuiscene/fsctl.fi \
    && ok "fsctl.fi enables viewport_set_wheel_overscroll on panes" || bad "fsctl.fi missing viewport_set_wheel_overscroll"
grep -q 'viewport.viewport_drag(v, dx, dy, now_ms)' kernel/user/fuiscene/fsctl.fi \
    && ok "fsctl.fi drives sub-pixel viewport_drag" || bad "fsctl.fi missing viewport_drag"
grep -q '(\*v).os_pull_t = now_ms - 60' kernel/user/fuiscene/fsctl.fi \
    && ok "fsctl.fi releases overscroll hold immediately on SCROLL_END" || bad "fsctl.fi missing immediate SCROLL_END release"

# Counter-proof mutants: each must fail the oracle
mutate() {
    local name=$1 expr=$2
    sed "$expr" tools/overscroll/oracle.fi > "$T/$name.fi"
    "$FIRNC" "$T/$name.fi" -o "$T/$name" 2>"$T/$name.err" || { bad "mutant $name did not compile"; return; }
    "$T/$name" >"$T/$name.out" 2>&1
    if grep -q '^FAIL ' "$T/$name.out"; then
        ok "counter-proof mutant $name caught red"
    else
        bad "counter-proof mutant $name stayed green!"
    fi
}

mutate wheelbounce 's/host_set_overscroll(&host, false)/host_set_overscroll(\&host, true)/'
mutate noendrelease 's/(\*v).os_pull_t = now_ms - 60/(\*v).os_pull_t = now_ms/'

# Counter-proof against the old physics: pinned lib with the pre-damping constants must turn the oracle red.
mutate_physics() {
    local lib="$T/oldlib" f
    mkdir -p "$lib/fui"
    for f in "$FIRN_TOOLCHAIN"/lib/*; do
        [ "$(basename "$f")" = fui ] || ln -s "$f" "$lib/$(basename "$f")"
    done
    for f in "$FIRN_TOOLCHAIN"/lib/fui/*; do ln -s "$f" "$lib/fui/$(basename "$f")"; done
    rm "$lib/fui/viewport.fi"
    sed -e 's/^const VP_BAND_FRAC: f64 = .*/const VP_BAND_FRAC: f64 = 1.0/' \
        -e 's/^const VP_BAND_MAX_PX: f64 = .*/const VP_BAND_MAX_PX: f64 = 100000.0/' \
        -e 's/^const VP_OVER_K: f64 = .*/const VP_OVER_K: f64 = 0.0004/' \
        -e 's/^const VP_OVER_C: f64 = .*/const VP_OVER_C: f64 = 0.024/' \
        "$FIRN_TOOLCHAIN/lib/fui/viewport.fi" > "$lib/fui/viewport.fi"
    FIRNLIB="$lib" "$FIRNC" tools/overscroll/oracle.fi -o "$T/oldphys" 2>"$T/oldphys.err" || { bad "old-physics build failed"; return; }
    "$T/oldphys" >"$T/oldphys.out" 2>&1
    if grep -q '^FAIL ' "$T/oldphys.out"; then
        ok "counter-proof old physics (big band, underdamped spring) caught red"
    else
        bad "counter-proof old physics stayed green!"
    fi
}
mutate_physics

echo "overscroll: $pass ok, $fail fail"
[ "$fail" -eq 0 ]
