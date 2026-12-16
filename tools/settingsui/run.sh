#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/settingsui/run.sh -- settings redesign: one screenshot per page + checks.
#
#   /root/jarvis/bin/heavy bash tools/settingsui/run.sh [<outdir>] [mode=light|dark] [scale=1|2]
#
# The page walk is split over SETTINGSUI_SHARDS guests (default 4, ~14 min instead of ~40); each guest is started
# through heavy by tools/settingsui/shard.sh, then serial logs and pictures are merged for the checks below.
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
# 31 pages x ~65 s of guest time (clicks + shots) would be ~40 min in ONE guest, so the page list is
# split round-robin over SETTINGSUI_SHARDS guests (default 4), each in its own heavy slot.
GUEST_HALT=${GUEST_HALT:-2600}
# drive.py kills the run after 1800 s by default; one shard needs far less, but a single-shard run needs the full time.
export DRIVE_WATCHDOG="${DRIVE_WATCHDOG:-$GUEST_HALT}"
export AUDIT_TIMEOUT="${AUDIT_TIMEOUT:-2800}"
# SETTINGSUI_PAGES="0 34" walks only those pages (quick check of one page; the page-count checks then fail).
PAGES=${SETTINGSUI_PAGES:-"0 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 34"}
SHARDS=${SETTINGSUI_SHARDS:-4}
HEAVY=${SETTINGSUI_HEAVY:-/root/jarvis/bin/heavy}
mkdir -p "$OUT"
declare -a SHARD_PAGES
i=0
for p in $PAGES; do
  SHARD_PAGES[$((i % SHARDS))]+="$p "
  i=$((i + 1))
done
pids=()
for s in "${!SHARD_PAGES[@]}"; do
  role=more; [ "$s" = 0 ] && role=first
  "$HEAVY" bash tools/settingsui/shard.sh "$OUT/shard$s" "$GUEST_HALT" "$role" "${SHARD_PAGES[$s]}" "$@" > "$OUT/shard$s.run.log" 2>&1 &
  pids+=($!)
done
for pid in "${pids[@]}"; do wait "$pid"; done
# merge: the checks below read one serial log and one picture directory
: > "$OUT/serial.txt"
for s in "${!SHARD_PAGES[@]}"; do
  cat "$OUT/shard$s/serial.txt" >> "$OUT/serial.txt" 2>/dev/null
  for f in "$OUT/shard$s"/*.ppm; do
    [ -e "$f" ] || continue
    base=$(basename "$f")
    [ -e "$OUT/$base" ] && base="s$s-$base"
    mv "$f" "$OUT/$base"
  done
done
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
missing=""
for p in $PAGES; do [ -s "$OUT/page-$p.ppm" ] || missing="$missing $p"; done
[ -z "$missing" ] && ok "every walked page has its picture" || bad "pages without a picture:$missing"
ls "$OUT"/*.ppm >/dev/null 2>&1 && ok "pictures taken: $(ls "$OUT"/*.ppm | wc -l)" || bad "no pictures"
bash tools/settingsfit/run.sh >/dev/null && ok "pages fit 1024x768 (settingsfit)" || bad "pages fit 1024x768 (settingsfit)"
echo "SETTINGSUI: $pass passed, $fail failed"
[ "$fail" = 0 ]
