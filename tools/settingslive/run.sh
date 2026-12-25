#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/settingslive/run.sh -- a change in Settings reaches the whole screen for an ORDINARY account.
#
#   /root/jarvis/bin/heavy bash tools/settingslive/run.sh [<outdir>]
#
# Boot with autologin of a non-root user: Settings > Dark must darken taskbar, title bar and desktop;
# a new background picture must show on the desktop and behind the desktop icons, without signing out.
# A second boot of a tree with the old behaviour (mutate.py) must fail exactly those checks.
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$PWD
. tools/lib/summary.sh
summary_begin SETTINGSLIVE
OUT=${1:-}
if [ -z "$OUT" ]; then OUT=$(mktemp -d); trap 'rm -rf "$OUT"' EXIT; fi
mkdir -p "$OUT"
python3 -I tools/settingslive/fixtures.py "$OUT"

boot() { # <tree> <name>
    mkdir -p "$OUT/$2"
    EH_APPEND=login EH_HOME_EXTRA="/users/tester/red.osym=$OUT/red.osym@0644 /users/secret.osym=$OUT/secret.osym@0600" DESIGNBUILD="$OUT/build-$2" \
        bash "$1/tools/design/eh6.sh" "$OUT/$2" res=1280x800 accel=kvm tafel=nein mode=light \
        moreprogs="glogin orientbus settingsd deskicons sh term" xfile=/etc/shadow="$OUT/shadow" \
        xfile=/etc/autologin="$OUT/autologin" drehbuch="$ROOT/tools/settingslive/drehbuch.txt" > "$OUT/$2.log" 2>&1 \
        || { tail -20 "$OUT/$2.log"; echo "FAIL boot $2"; return 1; }
    rm -rf "$OUT/build-$2"
}

rc=0
: > "$OUT/report"
judge() { python3 -I tools/settingslive/judge.py "$@" | tee -a "$OUT/report"; }
if grep -rqE 'deskwall|wpimage' kernel/user/deskicons.fi kernel/user/deskicons/; then
    echo "FAIL the icon layer loads a wallpaper of its own again" | tee -a "$OUT/report"; rc=1
else
    echo "OK   only the desktop paints the wallpaper" | tee -a "$OUT/report"
fi
boot "$ROOT" real || exit 1
judge "$OUT/real" || rc=1

mkdir -p "$OUT/tree"
tar --exclude=.git -cf - . | tar -xf - -C "$OUT/tree"
python3 -I tools/settingslive/mutate.py "$OUT/tree" || exit 1
boot "$OUT/tree" old || exit 1
judge "$OUT/old" --expect-red || rc=1
rm -rf "$OUT/tree"
summary_emit "$(grep -c '^OK' "$OUT/report")" "$(grep -c '^FAIL' "$OUT/report")" || rc=1
exit $rc
