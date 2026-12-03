#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/langswitch/run.sh -- the per-user language wins over /etc/locale.conf in a real sign-in.
#
#   bash tools/langswitch/run.sh <build dir of an ODB=1 image> [<build dir of an older image>]
#
#   A  /users/justin/config/locale=en, /etc/locale.conf=de, `jarvisd -i login justin`: the desktop and the
#      apps launcher, taskmgr, explorer, settings show no German word (screenshot + OCR)
#   B  counter-proof: the same with locale=de shows German words
#   C  optional older image (before the per-user locale): the same setup shows German words
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
BUILD=${1:?build dir}
OLD=${2:-}
TOKEN=${ODB_TOKEN_FILE:-/root/abbilder/odb.token}
APPS=${APPS:-"launcher taskmgr explorer settings"}
ABSENT=${ABSENT:-"Abbrechen,Datei,Hilfe,Löschen,Beenden,Bearbeiten,Ansicht,Speichern,Schließen,Öffnen,Rechner,Fehler,Verbinden,Konto,Nachricht,Ordner,Prozesse,Papierkorb,Sprache,Zurück,Suchen,Netzwerk,Anzeige"}
TMPD=$(mktemp -d)
trap 'for d in "$TMPD"/*/; do bash "$ROOT/tools/odbc/qemu.sh" stop "$d" >/dev/null 2>&1; done; rm -rf "$TMPD"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
ODBC="python3 -I $ROOT/tools/odbc/odbc.py"

ex() { local d=$1; shift; $ODBC --port "unix:$d/odb.sock" --token-file "$TOKEN" --timeout 60 exec "$@" 2>&1; }
shot() { $ODBC --port "unix:$1/odb.sock" --token-file "$TOKEN" --timeout 60 shot "$2" --format ppm > /dev/null 2>&1; }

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
    ex "$d" "/bin/sh -c 'mkdir -p /users/justin/config; echo $user_lang > /users/justin/config/locale; echo lang=de > /etc/locale.conf'" > "$d/setup.txt"
    ex "$d" "/bin/jarvisd -i login justin" > "$d/login.txt"
    while [ $i -lt 90 ] && ! grep -aq 'glogin: signed in as' "$d/com1.log"; do sleep 1; i=$((i+1)); done
    sleep 15
}

capture() {
    local d=$1 app
    shot "$d" "$d/desktop.ppm"
    for app in $APPS; do
        ex "$d" "/bin/sh -c '/bin/$app &'" > /dev/null
        sleep 10
        shot "$d" "$d/$app.ppm"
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

scenario en "$BUILD" en &
scenario de "$BUILD" de &
[ -n "$OLD" ] && scenario old "$OLD" en &
wait

check_all() {
    local name=$1 want=$2 label=$3 shotname
    [ -f "$TMPD/$name/err" ] && { bad "$label: $(cat "$TMPD/$name/err")"; return; }
    for shotname in desktop $APPS; do
        if [ ! -s "$TMPD/$name/$shotname.ppm" ]; then bad "$label $shotname: no screenshot"; continue; fi
        if german_free "$TMPD/$name/$shotname.ppm"; then got=clean; else got=german; fi
        [ "$got" = "$want" ] && ok "$label $shotname: $got" || bad "$label $shotname: $got ($(tr '\n' ' ' < "$TMPD/o.txt"))"
    done
}

check_all en clean "A user=en system=de"
check_all de german "B counter-proof user=de"
[ -n "$OLD" ] && check_all old german "C counter-proof old image"
echo "langswitch: $pass ok, $fail fail"
[ "$fail" = 0 ]
