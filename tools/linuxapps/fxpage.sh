#!/usr/bin/env bash
# tools/linuxapps/fxpage.sh <workdir> <outdir> -- Firefox in QEMU on one page, screenshots in <outdir>/shots.
# Env: FX_PAGE=<host html file> replaces the built-in page. FX_PREFS=<host file> is appended to user.js. FX_KEY=<qemu key> with FX_KEY_AT=<seconds> presses the
# key once.
# FX_CDM=<dir from probes/fetch-widevine.sh> preinstalls the Widevine module.
# FX_WAIT=<seconds> is how long the guest keeps Firefox up (default 420).
set -uo pipefail
cd "$(dirname "$0")/../.."
WD=${1:?workdir}
OUT=${2:?outdir}
mkdir -p "$OUT/shots"
SOCK="$OUT/mon.sock"
(
    i=0
    until grep -qa 'FXLOAD' "$OUT/ser.txt" 2>/dev/null; do
        sleep 5; i=$((i + 5)); [ "$i" -gt "${FX13_MAXWAIT:-1500}" ] && break
        [ -S "$SOCK" ] && printf 'screendump %s/shots/pre-%04d.ppm\n' "$OUT" "$i" | socat -t10 - "UNIX-CONNECT:$SOCK" > /dev/null 2>&1
        if [ -n "${FX_KEY:-}" ] && [ "$i" -eq "${FX_KEY_AT:-320}" ] && [ -S "$SOCK" ]; then
            printf 'sendkey %s\n' "$FX_KEY" | socat -t10 - "UNIX-CONNECT:$SOCK" > /dev/null 2>&1
        fi
        [ $((i % 30)) -ne 0 ] && rm -f "$OUT/shots/pre-$(printf %04d $((i - 5))).ppm"
    done
    for n in 1 2 3 4 5 6; do
        sleep 5; printf 'screendump %s/shots/post-%d.ppm\n' "$OUT" "$n" | socat -t10 - "UNIX-CONNECT:$SOCK" > /dev/null 2>&1
    done
    sleep 3; printf 'quit\n' | socat -t10 - "UNIX-CONNECT:$SOCK" > /dev/null 2>&1
) &
DP=$!
trap 'kill $DP 2>/dev/null' EXIT
PAGE_SPEC=
[ -z "${FX_PAGE:-}" ] || PAGE_SPEC="/etc/fxpage.html=$(realpath "$FX_PAGE")@644"
if [ -n "${FX_CDM:-}" ]; then
    PAGE_SPEC="$PAGE_SPEC /etc/cdm/@755"
    for f in libwidevinecdm.so manifest.json version prefs; do PAGE_SPEC="$PAGE_SPEC /etc/cdm/$f=$(realpath "$FX_CDM/$f")@755"; done
fi
[ -z "${FX_PREFS:-}" ] || PAGE_SPEC="$PAGE_SPEC /etc/fxprefs=$(realpath "$FX_PREFS")@644"
if [ -n "${FX_WAIT:-}" ]; then
    echo "$FX_WAIT" > "$OUT/fxwait"
    PAGE_SPEC="$PAGE_SPEC /etc/fxwait=$(realpath "$OUT/fxwait")@644"
fi
GUI=1 DONE=FX-END BLOCKS=${BLOCKS:-1000000} TMO=${TMO:-1600} MEM=${MEM:-3072} \
    KARGS="gfx disp wm wmdauer wmshell osum vfs bus fremdtrace nic nip=10.0.2.15/24 ngw=10.0.2.2 script=sh /etc/fx.sh;exit" \
    QEMU_EXTRA="-netdev user,id=n0 -device e1000,netdev=n0 -vga std" \
    EXTRA="/etc/fx3.sh=$PWD/tools/linuxapps/guest-fx13-page.sh@755 $PAGE_SPEC" \
    bash tools/linuxapps/run.sh "$WD" tools/linuxapps/guest-fx3-boot.sh "$OUT"
