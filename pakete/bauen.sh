#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# pakete/bauen.sh -- DIE PAKETE DIESES BAUMS BAUEN (wmplug x3, notes, stickwr, fvviewer, mail, jarvismini).
#
# Die Kette ist dieselbe wie bei tools/module/package.sh, nur ohne Kern:
#
#   kernel/user/<prog>.fi
#        │  firnc + ld (kernel/user/user.ld, USER_ENTRY=_F0.u_start)
#        ▼
#   pakete/wmplug-*/bau/<prog>.elf          <- Nutzlast, NICHT im Git
#        │  pkg/opk.py bauen  (dasselbe Format, das /bin/opk liest)
#        ▼
#   <ausgabe>/<name>-<fassung>.opk
#
# WARUM DIE REZEPTE IM GIT STEHEN UND DIE .opk NICHT: ein Paket ist ein
# Ergebnis, kein Quelltext. Wer es nachbauen will, ruft dieses Skript;
# wer wissen will, was drin ist, liest das Rezept.
#
# Fehlt `pkg/opk.py` (es liegt in einem anderen Baum), werden die ELFs
# trotzdem gebaut und der Paketschritt ausdruecklich uebersprungen --
# schweigend etwas auslassen waere das, was man spaeter fuer "gebaut"
# haelt.
#
#   bash pakete/bauen.sh [ausgabeverzeichnis]
set -uo pipefail
cd "$(dirname "$0")/.."
ROOT=$(pwd)
export FIRNLIB="$ROOT/lib"

OUT=${1:-/tmp/wmplug-pakete}
OPK=${OPK:-$(python3 tools/lib/opkpfad.py)}   # the old /root/orientos-install folder is gone
. tools/lib/firnenv.sh
mkdir -p "$OUT"

CRTDIR=$(mktemp -d)
trap 'rm -rf "$CRTDIR"' EXIT
CRT="$CRTDIR/crt.o"
as --64 -o "$CRT" kernel/user/crt.s || exit 1

# ein Ring-3-Programm uebersetzen: quelle, paketverzeichnis, name
elf() {
    local quelle=$1 paket=$2 name=$3
    if [ ! -f "$quelle" ]; then
        echo "   $name: $quelle fehlt (anderes Modul, noch nicht da)"
        return 1
    fi
    mkdir -p "$paket/bau"
    # sources built with the app profile (like the fvviewer gate): own entry, no crt
    if grep -qa -e '^profile app' -e '--profile=app' "$quelle"; then
        "$FIRNC" --profile=app -c "$quelle" -o "$paket/bau/$name.o" || return 1
        ld -T kernel/user/user.ld -o "$paket/bau/$name.elf" "$paket/bau/$name.o" || return 1
        strip --strip-all "$paket/bau/$name.elf"
    else
    "$FIRNC" "$quelle" -o "$paket/bau/$name.o" || return 1
    ld -T kernel/user/user.ld --defsym=USER_ENTRY=_F0.u_start \
        -o "$paket/bau/$name.elf" "$CRT" "$paket/bau/$name.o" || return 1
    fi
    rm -f "$paket/bau/$name.o"
    echo "   $name.elf $(stat -c%s "$paket/bau/$name.elf") Oktette"
    return 0
}

paket() { # verzeichnis
    local d=$1
    if [ ! -f "$OPK" ]; then
        echo "   $d: opk.py fehlt ($OPK) -- der Paketschritt faellt aus"
        return 0
    fi
    local nm
    nm=$(sed -n 's/^name=//p' "$d/rezept" | head -1)
    local fs
    fs=$(sed -n 's/^version=//p' "$d/rezept" | head -1)
    python3 "$OPK" bauen "$d/rezept" -o "$OUT/$nm-$fs.opk" | sed 's/^/   /'
}

# a service built with the app profile: own entry, no crt, no start file
service_elf() { # source dir name [compiler options]
    local quelle=$1 paket=$2 name=$3
    shift 3
    mkdir -p "$paket/bau"
    "$FIRNC" --profile=app "$@" -c "$quelle" -o "$paket/bau/$name.o" || return 1
    ld -T kernel/user/user.ld -o "$paket/bau/$name.elf" "$paket/bau/$name.o" || return 1
    strip --strip-all "$paket/bau/$name.elf"
    mv "$paket/bau/$name.elf" "$paket/bau/$name"
    rm -f "$paket/bau/$name.o"
    python3 tools/sdk/osdk.py check "$paket/INFO" --strict | sed 's/^/   /' || return 1
    python3 tools/k15/mksymbol.py "$paket" "$paket/bau/symbol" | sed 's/^/   /'
    echo "   $name $(stat -c%s "$paket/bau/$name") Oktette"
}

# a BUNDLE app (start + INFO + symbol, like tools/loader/pakete.sh): ELF, lint, symbol
app() { # source dir name
    local quelle=$1 paket=$2 name=$3
    elf "$quelle" "$paket" "$name" || return 1
    python3 tools/sdk/osdk.py check "$paket/INFO" --strict ${OSDK_FLAGS:-} | sed 's/^/   /' || return 1
    python3 tools/k15/mksymbol.py "$paket" "$paket/bau/symbol" | sed 's/^/   /'
}

echo "== die Programme =="
elf kernel/user/wmplug.fi   pakete/wmplug-werkzeug wmplug
elf kernel/user/pluguhr.fi  pakete/wmplug-uhr      pluguhr
elf kernel/user/plugregel.fi pakete/wmplug-regel   plugregel
elf kernel/user/notes.fi    pakete/notes           notes
elf kernel/user/stickwr.fi  pakete/stickwr         stickwr
app kernel/user/fvviewer.fi pakete/fvviewer        fvviewer
app kernel/user/mail.fi     pakete/mail            mail
app kernel/user/jarvismini.fi pakete/jarvismini    jarvismini
OSDK_FLAGS=--system app kernel/user/explorer.fi pakete/explorer explorer
# The video encoder runs three times faster than at the default level; the checks stay in.
service_elf kernel/app/jarvisd.fi pakete/jarvisd   jarvisd --opt-level=release-safe
elf kernel/user/jarvisctl.fi pakete/jarvisd jarvisctl
elf kernel/user/bridgegui.fi pakete/jarvisd bridgegui
# every package carries an action manifest (docs/ACTION-BUS.md, section 3)
for d in pakete/*/; do
    [ -f "$d/ACTIONS" ] || continue
    python3 tools/actionbus/manifest.py check "$d/ACTIONS" | sed 's/^/   /' || exit 1
done

XR_HOST_DIR=${XR_HOST_DIR:-/root/jarvis/data/orientos-xremote/v3}
XR_LIBS_DIR=${XR_LIBS_DIR:-/root/fxhp/fx-root}
if [ -f "$XR_HOST_DIR/freeviewer-host" ] && [ -f "$XR_LIBS_DIR/lib/ld-musl-x86_64.so.1" ]; then
    mkdir -p pakete/xremote/bau
    cp "$XR_HOST_DIR/freeviewer-host" pakete/xremote/bau/freeviewer-host
    bash tools/xremote/build-daemon.sh pakete/xremote/bau/xremoted
    bash tools/xremote/build-daemon.sh pakete/xremote/bau/xremote kernel/user/xrcli.fi
    cp "$XR_LIBS_DIR/lib/ld-musl-x86_64.so.1" pakete/xremote/bau/ld-musl-x86_64.so.1
    cp "$XR_LIBS_DIR/usr/lib/libgcc_s.so.1" pakete/xremote/bau/libgcc_s.so.1
    python3 tools/sdk/osdk.py check pakete/xremote/INFO --strict | sed 's/^/   /' || exit 1
    python3 tools/k15/mksymbol.py pakete/xremote pakete/xremote/bau/symbol | sed 's/^/   /'
else
    echo "   xremote: host binary or musl libs missing, package skipped"
fi

echo "== die Pakete =="
for d in pakete/wmplug-werkzeug pakete/wmplug-uhr pakete/wmplug-regel pakete/notes pakete/stickwr pakete/fvviewer pakete/mail pakete/jarvismini pakete/explorer pakete/jarvisd pakete/xremote; do
    if [ -d "$d/bau" ]; then
        paket "$d"
    else
        echo "   $d: ohne Nutzlast, uebersprungen"
    fi
done
echo "fertig in $OUT"
