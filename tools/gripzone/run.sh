#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/gripzone/run.sh -- gate for the window resize zone: invisible strip OUTSIDE the window, content inside.
#
#   bash tools/gripzone/run.sh
#
# 1. kernel/ui/wm/wmgripgeom.fi compiles for the kernel profile (it is the one function the window manager uses).
# 2. tools/gripzone/oracle.fi (host program on the same file) prints OK/FAIL per hit-test row: a point just inside the
#    window edge is content, just outside is resize, corners are diagonal L zones, frameless windows, 150/200 % scaling.
# 3. Wiring: wmgate.hit counts the strip as part of the window, cursor and press use wmgrip.mask, no second copy of the
#    zone rules is left in wmcursor/wminput.
# 4. NEGATIVE CONTROLS: the same oracle against a copy with the strip removed / the old inside zone must go red.
# What it does NOT measure: maximized / docked / fullscreen exclusion and the screen-edge clip (kernel/ui/wm/wmgrip.fi,
# need a booted window manager) and the real mouse cursor; those are checked on the device.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }

GEOM=kernel/ui/wm/wmgripgeom.fi
"$FIRNC" --profile=kernel -c "$GEOM" -o "$T/k.o" 2> "$T/k.err" && ok "wmgripgeom compiles with --profile=kernel" \
    || { bad "wmgripgeom does not compile with --profile=kernel"; head -5 "$T/k.err"; }

# run_oracle <kernel-root> <log>: build the oracle against <kernel-root>/ui/wm/wmgripgeom.fi
run_oracle() {
    FIRNLIB="$1" "$FIRNC" tools/gripzone/oracle.fi -o "$T/oracle" 2> "$T/o.err" || { head -10 "$T/o.err"; return 1; }
    "$T/oracle" > "$2" 2>&1
}

if run_oracle "$PWD/kernel" "$T/out.txt"; then
    nok=$(grep -c '^OK' "$T/out.txt"); nbad=$(grep -c '^FAIL' "$T/out.txt")
    sed -n 's/^FAIL /  FAIL  oracle: /p' "$T/out.txt"
    [ "$nbad" = 0 ] && ok "oracle: no FAIL row" || bad "oracle: $nbad FAIL rows"
    [ "$nok" -ge 50 ] && ok "oracle: $nok rows OK (>= 50)" || bad "oracle: only $nok rows OK (< 50)"
    pass=$((pass+nok))
else
    bad "oracle does not build"
fi

# mutate <name> <sed expression>: oracle against a broken copy must show FAIL rows
mutate() {
    mkdir -p "$T/$1/ui/wm"
    sed "$2" "$GEOM" > "$T/$1/ui/wm/wmgripgeom.fi"
    cmp -s "$GEOM" "$T/$1/ui/wm/wmgripgeom.fi" && { bad "control $1: sed changed nothing"; return; }
    run_oracle "$T/$1" "$T/$1.txt" >/dev/null
    n=$(grep -c '^FAIL' "$T/$1.txt")
    [ "$n" -gt 0 ] && ok "control $1: oracle goes red ($n FAIL rows)" || bad "control $1: oracle stayed green"
}
mutate nostrip 's/if px < 0 - out ||/if px < 0 ||/'
mutate inside 's/let left: bool = px < inset$/let left: bool = px < inset + 6/'
mutate nocorner 's/if px < corner \&\& px \* 2 < w {/if false {/'

grep -q 'wmgrip.in_strip(state, i, x, y)' kernel/ui/wm/wmgate.fi && ok "wmgate.hit counts the outside strip" || bad "wmgate.hit does not use wmgrip.in_strip"
grep -q 'wmgrip.mask' kernel/ui/wm/wmcursor.fi && ok "cursor shape uses wmgrip.mask" || bad "wmcursor does not use wmgrip.mask"
grep -q 'wmgrip.mask' kernel/ui/wm/wminput.fi && ok "press uses wmgrip.mask" || bad "wminput does not use wmgrip.mask"
grep -q 'fn grip_mask' kernel/ui/wm/wmcursor.fi && bad "old grip_mask still in wmcursor" || ok "no second copy of the zone rules in wmcursor"

echo "gripzone: $pass OK, $fail FAIL"
[ "$fail" = 0 ]
