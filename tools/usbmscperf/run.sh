#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
#   STICK_IMG=<new stick> [OLD_STICK_IMG=<stick before the fix>] bash tools/usbmscperf/run.sh
set -uo pipefail
cd "$(dirname "$0")/../.."
STICK_IMG=${STICK_IMG:?STICK_IMG = stick image built from this tree}
OLD_STICK_IMG=${OLD_STICK_IMG:-}
MAX_DESKTOP_OPS=${MAX_DESKTOP_OPS:-10000}
MIN_OLD_OPS=${MIN_OLD_OPS:-30000}
export BPS=${BPS:-35000000} IOPS=${IOPS:-2000} SETTLE=${SETTLE:-5} WAIT_DESKTOP=${WAIT_DESKTOP:-300}
pass=0; fail=0
ok()  { echo "  OK    $1"; pass=$((pass+1)); }
bad() { echo "  FAIL  $1"; fail=$((fail+1)); }
OUT=$(mktemp -d); trap 'rm -rf "$OUT"' EXIT

desktop_ops() { sed -n 's/^at_desktop rd_ops=\([0-9]*\).*/\1/p' "$1" | head -1; }

echo "== 1. xHCI stick throttled to $BPS B/s and $IOPS IOPS, default entry, sign in =="
bash tools/usbmscperf/drive.sh "$STICK_IMG" xhci > "$OUT/new.log" 2>&1
ops=$(desktop_ops "$OUT/new.log")
grep -q '^login_to_taskbar_s=[0-9]' "$OUT/new.log" && ok "desktop reached after sign-in" || bad "desktop not reached"
[ -n "$ops" ] && [ "$ops" -le "$MAX_DESKTOP_OPS" ] && ok "stick read commands up to the desktop: $ops (limit $MAX_DESKTOP_OPS)" || bad "stick read commands up to the desktop: ${ops:-none} (limit $MAX_DESKTOP_OPS)"

echo "== 2. counter-proof: the stick before the fix, same setup =="
if [ -z "$OLD_STICK_IMG" ]; then echo "  (OLD_STICK_IMG not set)"; else
    bash tools/usbmscperf/drive.sh "$OLD_STICK_IMG" xhci > "$OUT/old.log" 2>&1
    old=$(desktop_ops "$OUT/old.log")
    [ -n "$old" ] && [ "$old" -ge "$MIN_OLD_OPS" ] && ok "old stick: $old read commands (one per sector)" || bad "old stick: ${old:-none} read commands, expected >= $MIN_OLD_OPS"
fi
echo "USBMSCPERF: $pass ok, $fail fail"
[ "$fail" = 0 ]
