#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/welcome/consent.sh -- the crash report question, answered with real clicks by an ordinary account.
#
#   /root/jarvis/bin/heavy bash tools/welcome/consent.sh [<outdir>]
#
# Each run boots a device that was set up before the question existed (welcome.conf show=nein, no crashd.conf):
#   yes    Yes + Yes in the trusted dialog -> /etc/crashd.conf auto=true
#   veto   Yes + No in the trusted dialog  -> no auto=true
#   no     No                              -> no auto=true, no dialog
#   close  window closed without a choice  -> no auto=true
# Every run stores that the question was asked; the next boot with those files opens no window.
# German, because its texts are the longer ones.
# wizard: the question is a page of the first-start wizard, and its No leads to the last page.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/summary.sh
summary_begin WELCOMECONSENT
OUT=${1:-}
if [ -z "$OUT" ]; then OUT=$(mktemp -d); trap 'rm -rf "$OUT"' EXIT; fi
mkdir -p "$OUT"
pass=0; fail=0
ok()  { pass=$((pass+1)); printf 'OK   %s\n' "$1"; }
bad() { fail=$((fail+1)); printf 'FAIL %s\n' "$1"; }
python3 -I tools/settingslive/fixtures.py "$OUT"

OWNER=1000:1000
ASK='warteauf welcome: ready || 240
warte 4
foto 01-ask'
# Rects of kind 2 in window order: Yes, No.
CLICK_YES='klickauf wlnth2x0'
CLICK_NO='klickauf wlnth2x1'
SETTLED='warteauf welcome: crash question settled || 60
warte 3
foto 03-after'

boot() { # <tag> <welcome.conf> <crashd.conf or empty> <script>
    local dir="$OUT/$1" files
    mkdir -p "$dir"
    printf '%b' "$2" > "$dir.welcome"
    files="/etc/welcome.conf=$dir.welcome@0644:$OWNER"
    if [ -n "$3" ]; then printf '%b' "$3" > "$dir.crashd"; files="$files /etc/crashd.conf=$dir.crashd@0644:0:0"; fi
    printf '%s\n' "$4" > "$dir.script"
    EH_APPEND="login vfs" EH_MKFS_EXTRA="/proc/" EH_HOME_EXTRA="$files" DESIGNBUILD="$OUT/build" \
        bash tools/design/eh6.sh "$dir" res=1280x800 accel=kvm tafel=nein mode=light lang=de \
        moreprogs="glogin orientbus settingsd sh welcome" xfile=/etc/shadow="$OUT/shadow" \
        xfile=/etc/autologin="$OUT/autologin" drehbuch="$dir.script" > "$dir.log" 2>&1 \
        || { tail -20 "$dir.log"; bad "$1: the guest did not run"; return 1; }
}
from_disk() { bash tools/mkfsfi/mkfs.sh cat "$OUT/$1/disk.img" "$2" 2>/dev/null; }
said() { grep -qaF -- "$2" "$OUT/$1/serial.txt"; }
consent() { from_disk "$1" /etc/crashd.conf | grep -qx 'auto=true'; }

settled() { # <tag> <consent: yes|no>
    if [ "$2" = yes ]; then
        consent "$1" && ok "$1: consent stored" || bad "$1: /etc/crashd.conf has no auto=true"
    else
        consent "$1" && bad "$1: consent stored without a yes" || ok "$1: no consent stored"
    fi
    from_disk "$1" /etc/welcome.conf | grep -qx 'crash=asked' && ok "$1: marked as asked" || bad "$1: not marked as asked"
    from_disk "$1" /etc/welcome.conf | grep -qx 'show=nein' && ok "$1: show=nein kept" || bad "$1: show=nein lost"
    grep -qaE 'CRASH|EXCEPTION' "$OUT/$1/serial.txt" && bad "$1: crash lines" || ok "$1: no crash"
}

DIALOG='warteauf wm: trusted dialog up || 60
warte 3
foto 02-dialog'
boot yes 'show=nein\n' '' "$ASK
$CLICK_YES
$DIALOG
taste tab
warte 1
taste ret
$SETTLED" && settled yes yes
boot veto 'show=nein\n' '' "$ASK
$CLICK_YES
$DIALOG
taste ret
$SETTLED" && settled veto no
boot no 'show=nein\n' '' "$ASK
$CLICK_NO
$SETTLED" && { settled no no; said no 'trusted dialog up' && bad "no: a No needs no dialog" || ok "no: no dialog"; }
boot close 'show=nein\n' '' "$ASK
klickauf cap_close
warte 4
foto 03-after" && settled close no

if boot again "$(from_disk no /etc/welcome.conf)\n" '' 'warteauf taskbar: start x= || 240
warte 15
foto 01-desktop'; then
    said again 'welcome: ready' && bad "again: the question came back" || ok "again: the next boot does not ask"
fi

if boot wizard 'show=ja\np=2\n' '' "$ASK
$CLICK_NO
warteauf welcome: page 3 of 4 || 60
warte 3
foto 03-after"; then
    said wizard 'welcome: page 2 of 4' && ok "wizard: the question is page 2 of 4" || bad "wizard: page 2 of 4 missing"
    said wizard 'welcome: page 3 of 4' && ok "wizard: No leads to the last page" || bad "wizard: No does not move on"
    consent wizard && bad "wizard: consent stored without a yes" || ok "wizard: no consent stored"
fi
summary_emit "$pass" "$fail"
