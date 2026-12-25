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

# Fonts are store packages: the image gets the catalogue so the font list has something to pick.
python3 -I tools/fonts/stage.py tools/fonts/catalog.json assets/fonts "$OUT/fonts" > "$OUT/fonts.log" 2>&1 \
    || { cat "$OUT/fonts.log"; echo "FAIL the fonts do not stage"; exit 1; }
# /proc (a mount point plus the word `vfs`) as on a device: Settings finds the mouse there.
DISK_EXTRA="/proc/ /lib/fonts/ /lib/fonts/index=$OUT/fonts/lib/fonts/index@0644"
for dir in "$OUT"/fonts/lib/fonts/*/; do
    id=$(basename "$dir")
    DISK_EXTRA="$DISK_EXTRA /lib/fonts/$id/ /lib/fonts/$id/regular.ttf=${dir}regular.ttf@0644"
    [ -f "${dir}bold.ttf" ] && DISK_EXTRA="$DISK_EXTRA /lib/fonts/$id/bold.ttf=${dir}bold.ttf@0644"
done

# As on a device in use: these files exist and belong to root, so only settingsd can change them.
: > "$OUT/fonts.conf"
: > "$OUT/mouse.conf"

boot() { # <tree> <name> <script>
    mkdir -p "$OUT/$2"
    EH_APPEND="login vfs" EH_MKFS_EXTRA="$DISK_EXTRA" DESIGNBUILD="$OUT/build-${1##*/}" \
        EH_HOME_EXTRA="/users/tester/red.osym=$OUT/red.osym@0644 /users/secret.osym=$OUT/secret.osym@0600" \
        bash "$1/tools/design/eh6.sh" "$OUT/$2" res=1280x800 accel=kvm tafel=nein mode=light \
        moreprogs="glogin orientbus settingsd deskicons sh term" xfile=/etc/shadow="$OUT/shadow" \
        xfile=/etc/autologin="$OUT/autologin" xfile=/etc/fonts.conf="$OUT/fonts.conf" \
        xfile=/etc/mouse.conf="$OUT/mouse.conf" drehbuch="$ROOT/tools/settingslive/$3" > "$OUT/$2.log" 2>&1 \
        || { tail -20 "$OUT/$2.log"; echo "FAIL boot $2"; return 1; }
}

rc=0
: > "$OUT/report"
judge() { python3 -I tools/settingslive/judge.py "$@" | tee -a "$OUT/report"; }
# The table of all controls needs no guest: it runs first and also works as a quick check on its own.
python3 -I tools/settingslive/controls.py | tee -a "$OUT/report" || rc=1
if grep -rqE 'deskwall|wpimage' kernel/user/deskicons.fi kernel/user/deskicons/; then
    echo "FAIL the icon layer loads a wallpaper of its own again" | tee -a "$OUT/report"; rc=1
else
    echo "OK   only the desktop paints the wallpaper" | tee -a "$OUT/report"
fi
stored() { python3 -I tools/settingslive/stored.py "$@" | tee -a "$OUT/report"; }
boot "$ROOT" real drehbuch.txt || exit 1
judge "$OUT/real" || rc=1
boot "$ROOT" effects effects.txt || exit 1
judge "$OUT/effects" --effects || rc=1
stored "$OUT/effects" || rc=1

mkdir -p "$OUT/tree"
tar --exclude=.git -cf - . | tar -xf - -C "$OUT/tree"
python3 -I tools/settingslive/mutate.py "$OUT/tree" || exit 1
boot "$OUT/tree" old drehbuch.txt || exit 1
judge "$OUT/old" --expect-red || rc=1
boot "$OUT/tree" old-effects effects.txt || exit 1
judge "$OUT/old-effects" --effects --expect-red || rc=1
stored "$OUT/old-effects" --expect-red || rc=1
rm -rf "$OUT/tree" "$OUT"/build-*
summary_emit "$(grep -c '^OK' "$OUT/report")" "$(grep -c '^FAIL' "$OUT/report")" || rc=1
exit $rc
