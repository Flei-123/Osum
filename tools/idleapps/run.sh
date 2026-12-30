#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/idleapps/run.sh -- A FOREIGN ANIMATION MUST NOT MAKE THE DESKTOP PROGRAMS BUSY (r50).
#
#   [KEEP=<dir>] bash tools/idleapps/run.sh
#
# Surface Laptop 4, 30.12.2026, somebody surfing: taskbar, desktop, starter and deskicons together used 45 % of a
# core although nothing in them changed. kernel/user/animwin.fi animates a window at 30 Hz and counts the wakeups
# of the four over 30 s:
#   1. each of the four wakes less than APP_LIMIT times a second (old loops: 25 to 40);
#   COUNTER-PROOF: with the boot word `nowmwait` (WM_WAIT naps one tick like a polling loop) every one of the four
#   wakes more often than APP_LIMIT.
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
SMP=${IDLEAPPS_SMP:-4}
APP_LIMIT=${APP_LIMIT:-15}
APPS="taskbar desktop starter deskicons"
OUTD=$(mktemp -d)
trap '[ -n "${KEEP:-}" ] && mkdir -p "$KEEP" && cp "$OUTD"/*.serial.txt "$OUTD"/*.log "$KEEP/" 2>/dev/null; rm -rf "$OUTD"; kill $(jobs -p) 2>/dev/null' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
. tools/lib/firnenv.sh

run_case() { # <name> [kernel words]
    : > "$OUTD/flag"
    EH_SMP=$SMP DESIGNBUILD="$OUTD/build" bash tools/design/eh6.sh "$OUTD/$1" res=1280x800 accel=kvm \
        moreprogs="term animwin deskicons" "xfile=/etc/termdump=$OUTD/flag" drehbuch="$ROOT/tools/idleapps/script.txt" \
        ${2:+extra="$2"} > "$OUTD/$1.log" 2>&1
    cp "$OUTD/$1/serial.txt" "$OUTD/$1.serial.txt" 2>/dev/null || { tail -30 "$OUTD/$1.log"; return 1; }
}
# the terminal dumps its rows to the serial line: "animwin: wakes <program> s=<per second>"
wakes() { grep -ao "animwin: wakes $2 s=[0-9]*" "$OUTD/$1.serial.txt" | tail -1 | sed 's/.*s=//'; }

run_case normal
run_case old nowmwait
for a in $APPS; do
    v=$(wakes normal "$a")
    if [ -z "$v" ]; then bad "$a: no measurement"
    elif [ "$v" -lt "$APP_LIMIT" ]; then ok "$a wakes $v times a second (< $APP_LIMIT)"
    else bad "$a wakes $v times a second (limit $APP_LIMIT)"; fi
    o=$(wakes old "$a")
    if [ -n "$o" ] && [ "$o" -gt "$APP_LIMIT" ]; then ok "counter-proof: $a wakes $o times a second"
    else bad "counter-proof: $a only ${o:-?} times a second"; fi
done
echo "idleapps: $pass ok, $fail failed"
[ "$fail" -eq 0 ]
