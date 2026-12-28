#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/statekeep/run.sh -- quick-menu state (volume, mute, brightness) survives a reboot.
#
#   bash tools/statekeep/run.sh [repo-root]
#
# settingsd restores sound.volume / sound.mute / display.brightness after boot (gate setpersist
# proves that for values set over the action bus). The values only reach settingsd when the UI
# hands them over, so this gate checks the wiring: every program that writes the sound card
# or the backlight directly must also call kernel/user/statekeep.fi. Section 2 is the
# counter-proof: a copy of the tree with the calls removed must turn the check red.
set -uo pipefail
ROOT=${1:-$(cd "$(dirname "$0")/../.." && pwd)}
cd "$ROOT"
PASS=0; FAIL=0
ok()  { echo "  OK    $*"; PASS=$((PASS+1)); }
bad() { echo "  FAIL  $*"; FAIL=$((FAIL+1)); }

# file | needle for the direct device write | needles that must follow in the same file
WRITERS=(
  "kernel/user/qspanel/qplevels.fi|hwcaps.AS_VOLUME|statekeep.keep_volume"
  "kernel/user/qspanel/qplevels.fi|hwcaps.AS_MUTE|statekeep.keep_mute"
  "kernel/user/qspanel/qplevels.fi|hwcaps.DS_BRIGHT|statekeep.keep_brightness"
  "kernel/user/settings/setdevice.fi|AS_VOLUME|statekeep.keep_volume"
  "kernel/user/settings/setdevice.fi|AS_MUTE|statekeep.keep_mute"
  "kernel/user/taskbar/tbmedia.fi|hwcaps.AS_VOLUME|statekeep.keep_volume"
  "kernel/user/taskbar/tbmedia.fi|hwcaps.AS_MUTE|statekeep.keep_mute"
  "kernel/user/taskbar/tbinput.fi|AS_MUTE|statekeep.keep_mute"
)

check_tree() { # <root> -> number of unwired writers
    local root=$1 bad_n=0 row f dev want
    for row in "${WRITERS[@]}"; do
        IFS='|' read -r f dev want <<<"$row"
        if ! grep -aq "$dev" "$root/$f"; then echo "    $f: no write of $dev (table stale)"; bad_n=$((bad_n+1)); continue; fi
        if ! grep -aq "^import statekeep" "$root/$f" || ! grep -aq "$want" "$root/$f"; then
            echo "    $f writes $dev without $want"; bad_n=$((bad_n+1))
        fi
    done
    return $bad_n
}

echo "== 1. every direct writer hands its value to settingsd =="
check_tree "$ROOT" && ok "all ${#WRITERS[@]} writers call statekeep" || bad "unwired writers"

echo "== 2. keys match the schema =="
for k in sound.volume sound.mute display.brightness; do
    grep -q "^setting $k " etc/settings.schema && grep -aq "\"$k\\\\0\"" kernel/user/statekeep.fi \
        && ok "$k in schema and statekeep" || bad "$k missing in schema or statekeep"
done

echo "== 3. counter-proof: tree without the calls is red =="
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
for row in "${WRITERS[@]}"; do
    IFS='|' read -r f _ _ <<<"$row"
    mkdir -p "$T/$(dirname "$f")"
    sed -e '/statekeep\./d' -e '/^import statekeep/d' "$f" > "$T/$f"
done
check_tree "$T" > /dev/null && bad "counter-proof: unwired tree passes" || ok "counter-proof: unwired tree is red"

echo "STATEKEEP: $PASS ok, $FAIL failed"
[ "$FAIL" -eq 0 ]
