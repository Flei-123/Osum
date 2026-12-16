#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/hostscroll/run.sh -- host gate: a fuiapp host program scrolls by pixels and springs at the ends (r1327).
#   1. host.fi: forwarded sub-pixel / wheel / SCROLL_END events drive fui.viewport (pixel offset, band, spring)
#   2. static wiring: host forwards the events unchanged, fuiscene turns them into viewport pixels, pump ticks the spring
#   3. the host has no row-based scroll code of its own any more
#   4. counter-proof: every mutation of the sources (quantised delta, dropped SCROLL_END, no tick, row scroll back) is red
# No QEMU, seconds.   bash tools/hostscroll/run.sh
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }

FIRNLIB="$PWD/lib" "$FIRNC" --profile=app tools/hostscroll/host.fi -o "$T/host" > "$T/host.build" 2>&1
if "$T/host" > "$T/host.txt"; then
    ok "host test green ($(tail -1 "$T/host.txt"))"
    pass=$((pass + $(grep -c '^ok ' "$T/host.txt")))
else
    bad "host test red"; grep -v '^warning' "$T/host.build" | head -5; grep '^FAIL' "$T/host.txt" | head
fi

# static_checks <root>: prints one FAIL line per violated wiring rule, nothing when all hold.
static_checks() {
    local r="$1" h="$1/kernel/user/fuiapp/host"
    has() { grep -rqaF -- "$3" $2 || echo "FAIL $1"; }
    has "host forwards the sub-pixel delta to the canvas" "$h/hdraw.fi" 'lw_push(i, kind, ((x - hwcore.g(i, hbase.D_X)) << 16) | (y - hwcore.g(i, hbase.D_Y)), delta)'
    has "host forwards SCROLL_END" "$h/hdraw.fi" 'LE_SCROLL_END, 0, 0)'
    has "fuiapp keeps the sign of the 1/16 px delta" "$r/kernel/user/fuiapp.fi" '(b & 0xFFFF) | 0xFFFFFFFFFFFF0000'
    has "fuiscene converts 1/16 px to a float pixel delta" "$r/kernel/user/fuiscene/fsrun.fi" '(q16 as f64) / (fuiapp.SCROLL_UNIT as f64)'
    has "fuiscene scrolls the table viewport" "$r/kernel/user/fuiscene/fsrun.fi" 'fsctpix.scroll(k, delta'
    has "fuiscene releases the band at SCROLL_END" "$r/kernel/user/fuiscene/fsrun.fi" 'fsctpix.scroll_end(now)'
    has "the pump ticks the spring" "$r/kernel/user/fuiscene/fsrun.fi" 'fsctpix.tick('
    has "a table at its end hands the wheel to the pane" "$r/kernel/user/fuiscene/fsrun.fi" 'takes_wheel(chain, fsctpix.usable(k), fsctpix.vp(k), delta)'
    has "a text field at its end hands the wheel to the pane" "$r/kernel/user/fuiscene/fsrun.fi" 'takes_wheel(chain, fsedpix.usable(ek), fsedpix.vp(ek), delta)'
    has "the wheel is chained before the pane scrolls" "$r/kernel/user/fuiscene/fsrun.fi" 'if !side && inner_scroll(x, y, delta, true) {'
    has "a viewport without vertical room hands the touchpad scroll to the scrollable ancestor" "$r/kernel/user/fuiscene/fsctl.fi" 'if dx == 0.0 && dy != 0.0 && viewport.viewport_max_y(v) == 0.0 {'
    has "pane content height reaches the deepest child" "$r/kernel/user/fuiscene/fsctl.fi" 'ch = pane_content_h(cn)'
    has "pane scroll bar is in device pixels" "$r/kernel/user/fuiscene/fsctl.fi" 'viewport.viewport_set_bar(pane_vp(slot), fscore.sp(PANE_BAR) as usize)'
    if grep -rEqa 'fn (paint_list|paint_table|row_under|scroll_to|paint_scroll|row_h_of)\b' "$h"; then echo "FAIL row-based scroll code is back in the host"; fi
    if grep -rEa 'K_(LIST|TABLE)\b' "$h" | grep -qv '/hbase.fi:'; then echo "FAIL the host uses row list/table widgets again"; fi
}

real=$(static_checks "$PWD")
if [ -z "$real" ]; then ok "static wiring holds"; pass=$((pass+15)); else bad "static wiring"; echo "$real"; fi

mutant() { # name python-expression-on-s (file relative to root) old new  |  special 'add'
    local d="$T/m_$1"; rm -rf "$d"; mkdir -p "$d/kernel/user"
    cp kernel/user/fuiapp.fi "$d/kernel/user/"; cp -r kernel/user/fuiapp "$d/kernel/user/"; mkdir -p "$d/kernel/user/fuiscene"; cp kernel/user/fuiscene/fsrun.fi kernel/user/fuiscene/fsctl.fi "$d/kernel/user/fuiscene/"
    python3 -I - "$d/$2" "$3" "$4" <<'PYEOF'
import sys
p, old, new = sys.argv[1:4]
s = open(p, encoding="latin-1", newline="").read()
if old not in s:
    print("ANCHOR-MISSING"); sys.exit(2)
open(p, "w", encoding="latin-1", newline="").write(s.replace(old, new, 1))
PYEOF
    [ "$?" = 0 ] || { bad "mutation $1: anchor missing (the source changed, update this script)"; return; }
    if [ -n "$(static_checks "$d")" ]; then ok "mutation '$1' is caught"; else bad "mutation '$1' SURVIVED"; fi
}
mutant quantised-delta kernel/user/fuiapp/host/hdraw.fi '(y - hwcore.g(i, hbase.D_Y)), delta)' '(y - hwcore.g(i, hbase.D_Y)), delta & 0xFFF0)'
mutant dropped-scroll-end kernel/user/fuiapp/host/hdraw.fi 'LE_SCROLL_END, 0, 0)' 'LE_WHEEL, 0, 0)'
mutant lost-sign kernel/user/fuiapp.fi '(b & 0xFFFF) | 0xFFFFFFFFFFFF0000' '(b & 0xFFFF)'
mutant whole-units kernel/user/fuiscene/fsrun.fi '(q16 as f64) / (fuiapp.SCROLL_UNIT as f64)' '((q16 / fuiapp.SCROLL_UNIT) as f64)'
mutant no-spring-release kernel/user/fuiscene/fsrun.fi 'fsctpix.scroll_end(now)' 'false'
mutant no-tick kernel/user/fuiscene/fsrun.fi 'fsctpix.tick(' 'fsctpix.idle('
mutant no-table-chaining kernel/user/fuiscene/fsrun.fi 'takes_wheel(chain, fsctpix.usable(k), fsctpix.vp(k), delta)' 'true'
mutant no-field-chaining kernel/user/fuiscene/fsrun.fi 'takes_wheel(chain, fsedpix.usable(ek), fsedpix.vp(ek), delta)' 'true'
mutant box-only-content kernel/user/fuiscene/fsctl.fi 'ch = pane_content_h(cn)' 'ch = widget.w_h(e)'
mutant unscaled-bar kernel/user/fuiscene/fsctl.fi 'fscore.sp(PANE_BAR) as usize)' 'PANE_BAR as usize)'
mutant no-ancestor-chaining kernel/user/fuiscene/fsctl.fi 'if dx == 0.0 && dy != 0.0 && viewport.viewport_max_y(v) == 0.0 {' 'if dx == 0.0 && dy != 0.0 && viewport.viewport_max_y(v) == 0.0 && viewport.viewport_max_x(v) > 0.0 {'
mutant row-scroll-back kernel/user/fuiapp/host/hdraw.fi 'fn key_mod() -> u64 {' 'fn scroll_to(i: u64, z: u64) {
}

fn key_mod() -> u64 {'

printf '\nhostscroll: %d pass, %d fail\n' "$pass" "$fail"
[ "$fail" = 0 ]
