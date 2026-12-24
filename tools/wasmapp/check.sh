#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# THE check of a WASM app, the same for every app: folder quality, logic tests (native), build with the app ABI check,
# and the Node host run (light+dark x 100/150/200 % x DE+EN, persistence) with screenshots. No image, no QEMU.
# Usage: bash tools/wasmapp/check.sh [app-dir...]     (default: every app in pakete/wasm/)
#        FIRN_REPO=<firn checkout>   WASMAPP_OUT=<dir>  keeps packages and screenshots there (look at sheet.png)
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
. tools/lib/summary.sh
summary_begin WASMAPPS
FIRN_REPO=${FIRN_REPO:-/root/jarvis/projects/u_DiS4in7esMF1/firn}
FIRNC=${WASMAPP_FIRNC:-$FIRN_REPO/compiler/target/release/firnc}
FONT=$ROOT/assets/osum-sans.ttf
WORK=$(mktemp -d "${TMPDIR:-/tmp}/wasmapps.XXXXXX")
trap 'rm -rf "$WORK"; summary_guard' EXIT
OUT=${WASMAPP_OUT:-$WORK/out}

pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
# Runs a checker that prints its own OK/FAIL lines and counts them.
counted() {
    "$@" > "$WORK/step.log" 2>&1; local status=$?
    cat "$WORK/step.log"
    pass=$((pass + $(grep -c '^  OK ' "$WORK/step.log")))
    local red; red=$(grep -c '^  FAIL ' "$WORK/step.log")
    [ "$status" != 0 ] && [ "$red" = 0 ] && red=1 && echo "  FAIL  $2 ended with status $status"
    fail=$((fail + red))
}

logic_tests() {
    local app=$1 file found=0
    for file in "$app"/src/*_test.fi; do
        [ -f "$file" ] || continue
        found=1
        if (cd "$app/src" && FIRNLIB="$FIRN_REPO/lib" "$FIRNC" --test -o "$WORK/tests" "$(basename "$file")") > "$WORK/test.log" 2>&1; then
            ok "logic tests pass: $(basename "$file")"
        else
            bad "logic tests fail: $(basename "$file")"; tail -15 "$WORK/test.log"
        fi
    done
    [ $found = 1 ] || bad "no logic tests (src/*_test.fi)"
}

check_app() {
    local app=$1 name; name=$(basename "$app")
    echo "== $name =="
    counted python3 tools/wasmapp/meta.py "$app"
    logic_tests "$app"
    if ! python3 tools/sdk/osdk.py build "$app" --out "$OUT/$name" --firn "$FIRN_REPO" > "$WORK/build.log" 2>&1; then
        bad "package build"; tail -15 "$WORK/build.log"; return
    fi
    ok "package builds, imports are inside the app ABI"
    [ -f "$app/screens" ] || { bad "no screens file (window size and input script)"; return; }
    counted python3 tools/wasmapp/screens.py --wasm "$OUT/$name"/apps/*.osp/app.wasm --screens "$app/screens" \
        --firn "$FIRN_REPO" --font "$FONT" --out "$OUT/$name/screens"
}

if [ $# = 0 ]; then
    set -- pakete/wasm/*/
fi
for app in "$@"; do
    check_app "${app%/}"
done
summary_emit "$pass" "$fail" 1
