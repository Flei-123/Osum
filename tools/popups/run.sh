#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate: menus, long lists and tooltips that leave their window, at scale 1 and 2; in a signed-in session they are
# never program windows (task bar, Alt+Tab).
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/summary.sh; summary_begin popups
OUT=${1:-}
OWN=
if [ -z "$OUT" ]; then OUT=$(mktemp -d); OWN=$OUT; fi
trap 'summary_guard; [ -n "$OWN" ] && rm -rf "$OWN"; summary_exit_status || exit 1' EXIT
pass=0 fail=0
export DESIGNBUILD="${DESIGNBUILD:-$OUT/build}"
count() { # file of PASS/FAIL lines
    while IFS= read -r line; do
        case "$line" in
            "PASS  "*) pass=$((pass + 1)) ;;
            "FAIL  "*) fail=$((fail + 1)) ;;
        esac
    done < "$1"
}
PROGS="desktop taskbar settings launcher explorer edit sh echo ls cat theme popupdemo popupattack calc"
for scale in 1 2; do
    dir="$OUT/s$scale"
    mkdir -p "$dir"
    # popupdemo stands in for the file manager of the start menu: the launcher can only start registered programs
    AUDIT_MKFS_EXTRA="/bin/explorer=$DESIGNBUILD/popupdemo.elf" bash tools/design/audit.sh "$dir" accel=kvm \
        uitrace=yes uiscale="$scale" halt="${HALT:-600}" progs="$PROGS" \
        drehbuch="$(pwd)/tools/popups/script.txt" > "$dir.log" 2>&1
    python3 -I tools/popups/check.py "$dir" "$dir.log" "scale $scale" | tee "$dir.checks"
    count "$dir.checks"
done
dir="$OUT/session"
mkdir -p "$dir"
AUDIT_MKFS_EXTRA="/bin/explorer=$DESIGNBUILD/popupdemo.elf /bin/calc=$DESIGNBUILD/popupattack.elf" \
    bash tools/design/audit.sh "$dir" accel=kvm uitrace=yes halt="${HALT:-600}" progs="glogin $PROGS" autologin=tester extra="anmeldung wmshell" \
    drehbuch="$(pwd)/tools/popups/session.txt" > "$dir.log" 2>&1
python3 -I tools/popups/check_session.py "$dir" | tee "$dir.checks"
count "$dir.checks"
# 16 checks per scale and 14 of the session: fewer means a run was cut short
summary_emit "$pass" "$fail" 46
