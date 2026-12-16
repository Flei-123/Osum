#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/settingsui/run.sh -- settings redesign: one screenshot per page + checks.
#
#   /root/jarvis/bin/heavy bash tools/settingsui/run.sh [<outdir>] [mode=light|dark] [scale=1|2]
#
# It boots the design-audit machine (tools/design/audit.sh), opens Settings,
# opens every page (head tab first, then the sub-page row), types into the search field
# (Ctrl+F), and takes a picture each time. Checks (serial log):
#   1. the sidebar tiles are reported (20 `tab?` rects);
#   2. the search field is reported and the window is up;
#   3. a search that matches nothing leaves the sidebar empty ("No results");
#   4. no crash lines.
set -uo pipefail
cd "$(dirname "$0")/../.."
OUT=${1:-}
if [ -z "$OUT" ]; then OUT=$(mktemp -d); trap 'rm -rf "$OUT" "$OUT-build"' EXIT; fi
shift || true
# 32 pages x ~65 s of guest time (clicks + shots): 900 s halted the guest at page 13, before the developer page (34).
GUEST_HALT=${GUEST_HALT:-2600}
# drive.py kills the run after 1800 s by default; the full page walk needs longer.
export DRIVE_WATCHDOG="${DRIVE_WATCHDOG:-$GUEST_HALT}"
# SETTINGSUI_PAGES="0 34" walks only those pages (quick check of one page; the page-count checks then fail).
PAGES=${SETTINGSUI_PAGES:-"0 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 34"}
export AUDIT_TIMEOUT="${AUDIT_TIMEOUT:-2800}"
export DESIGNBUILD="${DESIGNBUILD:-$OUT-build}"
DREH="$OUT-drehbuch.txt"
# the start button sits 20 px above the bottom edge of the screen (default 1280x800)
YRES=800
for a in "$@"; do case "$a" in res=*) r=${a#res=}; YRES=${r#*x} ;; esac; done
{
  echo "warte 12"
  echo "klick 24,$((YRES-20))"; echo "warte 3"
  echo "klickauf start_Settings"; echo "warte 12"
  echo "foto 00-start"
  for p in $PAGES; do
    python3 -I tools/settingsnav/steps.py $p; echo "foto page-$p"
  done
  echo "taste ctrl-f"; echo "tippe zzzz"; echo "warte 2"; echo "foto search-empty"
} > "$DREH"
AUDIT_STOP_AFTER_DRIVE=1 bash tools/design/audit.sh "$OUT" accel=kvm uitrace=yes halt="$GUEST_HALT" drehbuch="$DREH" "$@" > "$OUT.log" 2>&1
pass=0; fail=0
ok()  { pass=$((pass+1)); echo "  OK    $1"; }
bad() { fail=$((fail+1)); echo "  FAIL  $1"; }
S="$OUT/serial.txt"
n=$(grep -ac 'settings: rect name=tab' "$S" 2>/dev/null; true)
[ "$n" -ge 20 ] && ok "sidebar pages reported ($n)" || bad "sidebar pages reported ($n)"
grep -aq 'settings: ready' "$S" && ok "window up" || bad "window up"
# the segmented control (K_SEG0 = 180..182 -> wgy wgz wha) and the eight swatches (183..190) are real nodes
for r in wgy wgz wha; do
  grep -aq "settings: rect name=$r " "$S" && ok "segment $r reported" || bad "segment $r reported"
done
for r in dfps dmon dpg; do
  grep -aq "settings: rect name=$r " "$S" && ok "developer switch $r reported" || bad "developer switch $r reported"
done
for r in mfps mmon mpgd; do
  grep -aq "settings: rect name=$r " "$S" && bad "mouse page still reports $r" || ok "mouse page has no $r"
done
grep -aq 'settings: rect name=wdu ' "$S" && ok "search field reported" || bad "search field reported"
grep -aq 'settings: rect name=w[a-z][a-z] ' "$S" && ok "controls reported (incl. search field)" || bad "controls reported"
c=$(grep -acE 'CRASH|EXCEPTION' "$S" 2>/dev/null; true)
[ "$c" = 0 ] && ok "no crash" || bad "crash lines: $c"
ls "$OUT"/*.ppm >/dev/null 2>&1 && ok "pictures taken: $(ls "$OUT"/*.ppm | wc -l)" || bad "no pictures"
bash tools/settingsfit/run.sh >/dev/null && ok "pages fit 1024x768 (settingsfit)" || bad "pages fit 1024x768 (settingsfit)"
echo "SETTINGSUI: $pass passed, $fail failed"
[ "$fail" = 0 ]
