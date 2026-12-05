#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/langswitch/run.sh -- the per-user language wins over /etc/locale.conf in a real sign-in.
#
#   bash tools/langswitch/run.sh <build dir of an ODB=1 image> [<build dir of an older image>]
#
#   A  /users/justin/config/locale=en, /etc/locale.conf=de, `jarvisd -i login justin`: the desktop and the
#      apps launcher, taskmgr, explorer, settings show no German word (screenshot + OCR; dev permissions pushed so jarvisd -i is allowed)
#   B  counter-proof: the same with locale=de shows German words on at least 2 screens (OCR on 512x384 misses some)
#   C  optional older image (before the per-user locale): the same setup shows German words
#   D  live switch: user locale=de, taskmgr / settings opened one after the other; the locale file is changed to en
#      while the window stays open and it must lose its German words (and show them before the switch)
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
BUILD=${1:?build dir}
OLD=${2:-}
TOKEN=${ODB_TOKEN_FILE:-/root/abbilder/odb.token}
MIN_GERMAN_SHOTS=${MIN_GERMAN_SHOTS:-2}
APPS=${APPS:-"launcher taskmgr explorer settings"}
ABSENT=${ABSENT:-"Abbrechen,Datei,Hilfe,Löschen,Beenden,Bearbeiten,Ansicht,Speichern,Schließen,Öffnen,Rechner,Fehler,Verbinden,Konto,Nachricht,Ordner,Prozesse,Papierkorb,Sprache,Zurück,Suchen,Netzwerk,Anzeige"}
TMPD=$(mktemp -d)
trap 'for d in "$TMPD"/*/; do bash "$ROOT/tools/odbc/qemu.sh" stop "$d" >/dev/null 2>&1; done; rm -rf "$TMPD"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
ODBC="python3 -I $ROOT/tools/odbc/odbc.py"

odb() {
    local d=$1 out i=0; shift
    while [ $i -lt 5 ]; do
        out=$(timeout 60 $ODBC --port "unix:$d/odb.sock" --token-file "$TOKEN" --timeout 40 "$@" 2>&1)
        case "$out" in *EAUTH*) sleep 2; i=$((i+1)) ;; *) echo "$out"; return 0 ;; esac
    done
    echo "$out"
}
ex() { local d=$1; shift; odb "$d" exec "$@"; }
shot() { odb "$1" shot "$2" > /dev/null; }

boot() {
    local name=$1 build=$2
    local d="$TMPD/$name"; mkdir -p "$d"
    cp --reflink=auto "$(ls "$build"/*-usb.img | head -1)" "$d/disk.img"
    bash "$ROOT/tools/odbc/qemu.sh" start "$d/disk.img" "$d" 2 1536 > "$d/start.txt" 2>&1 || return 1
    $ODBC --port "unix:$d/odb.sock" --token-file "$TOKEN" wait 240 > "$d/wait.txt" 2>&1 || return 1
    local i=0
    while [ $i -lt 120 ] && ! grep -aq 'glogin: ready' "$d/com1.log" 2>/dev/null; do sleep 1; i=$((i+1)); done
    sleep 5
}

sign_in() {
    local d=$1 user_lang=$2 i=0
    odb "$d" push "$ROOT/assets/jarvis/permissions-hp-dev.conf" /etc/jarvis/permissions.conf > "$d/perm.txt"
    ex "$d" "/bin/sh -c 'echo $user_lang > /users/justin/config/locale; echo lang=de > /etc/locale.conf'" > "$d/setup.txt"
    ex "$d" "/bin/jarvisd -i login justin" > "$d/login.txt"
    while [ $i -lt 90 ] && ! grep -aq 'glogin: signed in as' "$d/com1.log"; do sleep 1; i=$((i+1)); done
    sleep 15
}

capture() {
    local d=$1 app
    shot "$d" "$d/desktop.png"
    for app in $APPS; do
        ex "$d" "/bin/sh -c '/bin/$app &'" > /dev/null
        sleep 10
        shot "$d" "$d/$app.png"
        ex "$d" "/bin/sh -c 'kill \$(pidof $app)'" > /dev/null
        sleep 2
    done
}

german_free() { python3 tools/i18naudit/check.py ocr "$1" "" "$ABSENT" > "$TMPD/o.txt"; }

scenario() {
    local name=$1 build=$2 user_lang=$3
    boot "$name" "$build" || { echo "boot failed" > "$TMPD/$name/err"; return; }
    sign_in "$TMPD/$name" "$user_lang"
    capture "$TMPD/$name"
}

LIVE_APPS=${LIVE_APPS:-"taskmgr settings"}
LIVE_WAIT=${LIVE_WAIT:-8}

live_scenario() {
    local d="$TMPD/live" app
    boot live "$BUILD" || { echo "boot failed" > "$d/err"; return; }
    sign_in "$d" de
    for app in $LIVE_APPS; do
        ex "$d" "/bin/sh -c 'echo de > /users/justin/config/locale'" > /dev/null
        ex "$d" "/bin/sh -c '/bin/$app &'" > /dev/null
        sleep 10
        shot "$d" "$d/before-$app.png"
        ex "$d" "/bin/sh -c 'echo en > /users/justin/config/locale'" > /dev/null
        sleep "$LIVE_WAIT"
        shot "$d" "$d/after-$app.png"
        ex "$d" "/bin/sh -c 'kill \$(pidof $app)'" > /dev/null
        sleep 2
    done
}

scenario en "$BUILD" en &
scenario de "$BUILD" de &
[ -n "$OLD" ] && scenario old "$OLD" en &
live_scenario &
wait

check_all() {
    local name=$1 want=$2 label=$3 shotname
    [ -f "$TMPD/$name/err" ] && { bad "$label: $(cat "$TMPD/$name/err")"; return; }
    for shotname in desktop $APPS; do
        if [ ! -s "$TMPD/$name/$shotname.png" ]; then bad "$label $shotname: no screenshot"; continue; fi
        if german_free "$TMPD/$name/$shotname.png"; then got=clean; else got=german; fi
        [ "$got" = "$want" ] && ok "$label $shotname: $got" || bad "$label $shotname: $got ($(tr '\n' ' ' < "$TMPD/o.txt"))"
    done
}

check_some() {
    local name=$1 label=$2 shotname hits=0
    for shotname in desktop $APPS; do
        [ -s "$TMPD/$name/$shotname.png" ] || continue
        german_free "$TMPD/$name/$shotname.png" || hits=$((hits+1))
    done
    [ "$hits" -ge "$MIN_GERMAN_SHOTS" ] && ok "$label: $hits screens show German words" || bad "$label: only $hits screens show German words"
}

check_all en clean "A user=en system=de"
check_some de "B counter-proof user=de"
[ -n "$OLD" ] && check_some old "C counter-proof old image"
check_live() {
    local app german_before=0
    [ -f "$TMPD/live/err" ] && { bad "D live: $(cat "$TMPD/live/err")"; return; }
    for app in $LIVE_APPS; do
        german_free "$TMPD/live/before-$app.png" || german_before=$((german_before+1))
        if german_free "$TMPD/live/after-$app.png"; then ok "D $app after the live switch: clean"; else bad "D $app after the live switch still German ($(tr '\n' ' ' < "$TMPD/o.txt"))"; fi
    done
    [ "$german_before" -ge 1 ] && ok "D before the switch $german_before of the live windows show German" || bad "D no live window showed German before the switch (setup invalid)"
}

check_live
echo "langswitch: $pass ok, $fail fail"
[ "$fail" = 0 ]
