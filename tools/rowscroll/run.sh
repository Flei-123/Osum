#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/rowscroll/run.sh -- host gate for lib/fui/rowscroll.fi (pixel scroll model of row lists, r1302 part 2) plus MUTATIONS:
# every mutated copy of the lib must turn tools/rowscroll/host.fi red. No QEMU, seconds.
#   bash tools/rowscroll/run.sh
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }

build_run() { # libdir out -> exit code of the test, output in $2.txt
    FIRNLIB="$1" "$FIRNC" --profile=app tools/rowscroll/host.fi -o "$2" > "$2.build" 2>&1 || return 99
    "$2" > "$2.txt"
}

build_run "$PWD/lib" "$T/real"; rc=$?
if [ "$rc" = 0 ]; then
    ok "host test green ($(tail -1 "$T/real.txt"))"
    pass=$((pass + $(grep -c '^ok ' "$T/real.txt")))
else
    bad "host test rc=$rc"; grep -v '^warning' "$T/real.build" | head; grep '^FAIL' "$T/real.txt" | head
fi

# Static wiring: tables must scroll, draw and hit-test through fsctpix (the viewport), not through whole-row index arithmetic.
wired() { # description file pattern
    grep -q -- "$3" "$2" && ok "$1" || bad "$1 (missing in $2)"
}
wired "wheel/touchpad scroll goes through the table viewport" kernel/user/fuiscene/fsrun.fi 'fsctpix.scroll(k, delta'
wired "discrete wheel goes through the table viewport" kernel/user/fuiscene/fsrun.fi 'fsctpix.scroll_rows('
wired "SCROLL_END releases the table band" kernel/user/fuiscene/fsrun.fi 'fsctpix.scroll_end(now)'
wired "pump ticks the table springs" kernel/user/fuiscene/fsrun.fi 'fsctpix.tick('
wired "table rows are drawn at the pixel origin" kernel/user/fuiscene/fsdraw.fi 'fsctpix.row_y(k, ri)'
wired "table draw is clipped to the body" kernel/user/fuiscene/fsdraw.fi 'canvas.clip_push_rect(cv, x as f64, by as f64'
wired "table hit test uses the pixel origin" kernel/user/fuiscene/fsdraw.fi 'fsctpix.row_at_y(k, y)'
if grep -q 's_ct_top\[(k) as usize\] + (y - by)' kernel/user/fuiscene/fsdraw.fi; then bad "row-index hit test arithmetic is back in fsdraw.fi"; else ok "no row-index hit test arithmetic left in fsdraw.fi"; fi

mutate() { # name old new
    local d="$T/m_$1"
    rm -rf "$d"; mkdir -p "$d"; cp -r lib "$d/lib"
    python3 -I - "$d/lib/fui/rowscroll.fi" "$2" "$3" <<'PYEOF'
import sys
p, old, new = sys.argv[1:4]
s = open(p).read()
if old not in s:
    print("MUTATION-ANCHOR-MISSING"); sys.exit(2)
open(p, "w").write(s.replace(old, new, 1))
PYEOF
    [ "$?" = 0 ] || { bad "mutation $1: anchor missing (the lib changed, update this script)"; return; }
    build_run "$d/lib" "$d/t"; local r=$?
    if [ "$r" != 0 ] && [ "$r" != 99 ]; then ok "mutation '$1' is caught ($(grep -c '^FAIL' "$d/t.txt") red)"
    elif [ "$r" = 99 ]; then bad "mutation '$1' does not even compile"
    else bad "mutation '$1' SURVIVED (test stays green)"; fi
}
mutate hit-ignores-origin "let n: i64 = y_rel - rs_origin_px(v)" "let n: i64 = y_rel"
mutate origin-snaps-to-rows "let y: f64 = viewport.viewport_content_y(v) - viewport.viewport_y(v)" "let y: f64 = 0.0 - ((viewport.viewport_off_y(v) as u64) / 24 * 24) as f64"
mutate origin-drops-band "let y: f64 = viewport.viewport_content_y(v) - viewport.viewport_y(v)" "let y: f64 = 0.0 - viewport.viewport_off_y(v)"
mutate no-release "(*v).os_pull_t = now_ms - RELEASE_HOLD_MS" "(*v).os_pull_t = now_ms"
mutate no-geometry-content "viewport.viewport_set_content(v, 1.0, (rows * row_h) as f64)" "viewport.viewport_set_content(v, 1.0, 1.0)"
mutate no-band "viewport.viewport_set_wheel_overscroll(v, true)" "viewport.viewport_set_overscroll(v, false)"
mutate top-row-rounds-up "return (viewport.viewport_off_y(v) as u64) / row_h" "return ((viewport.viewport_off_y(v) as u64) + row_h - 1) / row_h"
mutate row-y-no-origin "return rs_origin_px(v) + (row * row_h) as i64" "return (row * row_h) as i64"

echo "rowscroll: $pass ok, $fail fail"
[ "$fail" = 0 ]
