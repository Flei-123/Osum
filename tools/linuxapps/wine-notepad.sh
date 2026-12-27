#!/usr/bin/env bash
set -uo pipefail
cd "$(dirname "$0")/../.."
WD=${1:?workdir from prep-wine.sh}
OUT=${2:-$(mktemp -d)}
. tools/lib/tmpdir.sh
osum_tmp_guard "${2:-}" "$OUT"
mkdir -p "$OUT"
if [ -z "${KERNEL:-}" ]; then
    ./tools/build-kernel.sh "$OUT/k0.img" --stufe 0 --base "${WIDE_KERNEL_BASE:-0x4000000}" > "$OUT/kernel.log" 2>&1 || { echo "  FAIL  wide kernel build"; tail -5 "$OUT/kernel.log"; exit 1; }
    export KERNEL=$OUT/k0.img
fi
ATTEMPTS=${NP_ATTEMPTS:-3}
STATUS_GREEN=0
STATUS_RED=1
STATUS_WINESERVER_ASSERT=3
RUN=
SOCK=
DP=
trap 'kill $DP 2>/dev/null' EXIT

mon() { printf '%s\n' "$1" | socat -t10 - "UNIX-CONNECT:$SOCK" > /dev/null 2>&1; }

wait_serial() {
    local pattern=$1 cap=$2 waited=0
    until grep -qa -- "$pattern" "$RUN/ser.txt" 2>/dev/null || [ "$waited" -ge "$cap" ]; do sleep 3; waited=$((waited + 3)); done
}

poll_white() {
    local n=0
    while [ "$n" -lt "${NP_POLLS:-40}" ]; do
        mon "screendump $RUN/window.ppm"; sleep 3
        python3 -I -c "import sys; sys.path.insert(0, 'tools/linuxapps'); import notepad_pix as p; sys.exit(0 if p.white(p.read_ppm('$RUN/window.ppm')) >= p.MIN_WHITE else 1)" 2>/dev/null && return 0
        sleep "${NP_POLLGAP:-5}"; n=$((n + 1))
    done
    return 1
}

type_text() {
    local k
    for k in h e l l o spc w o r l d shift-1; do mon "sendkey $k"; sleep 1; done
}

save_as() {
    local k
    mon "sendkey ctrl-s"; sleep "${NP_DIALOGWAIT:-30}"
    mon "screendump $RUN/dialog.ppm"; sleep 3
    for k in c shift-semicolon backslash s a v e d dot t x t; do mon "sendkey $k"; sleep 1; done
    mon "sendkey ret"; sleep "${NP_SAVEWAIT:-15}"
    mon "screendump $RUN/saved.ppm"; sleep 3
    mon "sendkey alt-f4"
}

discard_and_close() {
    mon "sendkey alt-f4"; sleep 4
    mon "sendkey n"; sleep 4
    mon "sendkey ret"
}

drive_guest() {
    wait_serial 'wayd: ready' 900
    sleep 3
    mon "screendump $RUN/baseline.ppm"; sleep 3
    wait_serial 'wayd: window c=' "${NP_WINDOWCAP:-900}"
    sleep "${NP_SETTLE:-10}"
    poll_white
    sleep 5
    [ "${NP_TYPE:-1}" -eq 1 ] && type_text
    sleep "${NP_TYPEWAIT:-8}"
    mon "screendump $RUN/typed.ppm"; sleep 3
    if [ "${NP_SAVE:-1}" -eq 1 ]; then save_as; else discard_and_close; fi
}

run_vm() {
    DRIVE=${DRIVE:-ahci} SPEC=${SPEC:-$WD/run/spec.txt} GUI=1 DONE=FX-END BLOCKS=${BLOCKS:-2400000} INODES=${INODES:-20000} TMO=${TMO:-1500} MEM=${MEM:-3072} \
        EXTRA="/etc/wine-notepad.sh=$OUT/np-guest.sh@755 /usr/bin/winerun=tools/linuxapps/winerun.sh@755" \
        KARGS="${NP_KARGS:-gfx disp wm wmdauer wmshell osum vfs bus} script=sh /etc/fx.sh;exit" \
        bash tools/linuxapps/run.sh "$WD" tools/linuxapps/guest-wine-notepad-boot.sh "$RUN" > "$RUN.log" 2>&1
}

judge() {
    local ok=1 result saved closed
    for f in baseline window typed; do [ -s "$RUN/$f.ppm" ] || { echo "  FAIL  no screenshot $f"; ok=0; }; done
    result=$(python3 -I tools/linuxapps/notepad_pix.py "$RUN/baseline.ppm" "$RUN/window.ppm" "$RUN/typed.ppm" 2>&1)
    echo "  pixel: $result"
    if grep -aq '^WINE-NP FATAL' "$RUN/ser.clean" 2>/dev/null; then
        echo "  FAIL  $(grep -a '^WINE-NP FATAL' "$RUN/ser.clean" | head -1)"
        return $STATUS_WINESERVER_ASSERT
    fi
    if [ "${NP_SAVE:-1}" -eq 1 ]; then
        saved=$(grep -a '^WINE-NP saved: ' "$RUN/ser.clean" 2>/dev/null | tail -1 | cut -d' ' -f3-)
        echo "  saved file content: '$saved'"
        [ "$saved" = "hello world!" ] || { echo "  FAIL  saved file does not hold the typed text"; ok=0; }
        closed=$(grep -a '^WINE-NP exit rc=' "$RUN/ser.clean" 2>/dev/null | tail -1)
        echo "  close: '$closed'"
        [ "$closed" = "WINE-NP exit rc=0" ] || { echo "  FAIL  Notepad did not exit cleanly after Alt+F4"; ok=0; }
    fi
    [ "$ok" -eq 1 ] && [ "${result%% *}" = green ] && return $STATUS_GREEN
    return $STATUS_RED
}

attempt() {
    RUN=$OUT/run$1
    mkdir -p "$RUN"
    SOCK=$RUN/mon.sock
    echo "  attempt $1 start $(date +%T) TMO=${TMO:-1500}"
    drive_guest &
    DP=$!
    run_vm
    kill $DP 2>/dev/null; wait $DP 2>/dev/null
    echo "  attempt $1 end $(date +%T)"
    judge
}

for name in $(compgen -v NP_); do printf '%s=%q\n' "$name" "${!name}"; done > "$OUT/np-guest.sh"
cat tools/linuxapps/guest-wine-notepad.sh >> "$OUT/np-guest.sh"

flakes=0
n=1
while true; do
    attempt "$n"; status=$?
    [ "$status" -eq $STATUS_WINESERVER_ASSERT ] || break
    flakes=$((flakes + 1))
    [ "$n" -lt "$ATTEMPTS" ] || break
    n=$((n + 1))
done
echo "  attempts=$n wineserver_assertions=$flakes"

if [ "${NP_TYPE:-1}" -eq 0 ]; then
    [ "$status" -ne $STATUS_GREEN ] || { echo "LINUXAPPS-WINE-NOTEPAD-COUNTER: green without typing, the checks are blind"; exit 1; }
    [ "$status" -ne $STATUS_WINESERVER_ASSERT ] || { echo "LINUXAPPS-WINE-NOTEPAD-COUNTER: inconclusive, wineserver assertion in every attempt"; exit 1; }
    echo "LINUXAPPS-WINE-NOTEPAD-COUNTER: red without typing, as expected"
    exit 0
fi
if [ "$status" -eq $STATUS_GREEN ]; then echo "LINUXAPPS-WINE-NOTEPAD: green"; exit 0; fi
echo "LINUXAPPS-WINE-NOTEPAD: red"
grep -a '^WINE' "$RUN/ser.clean" 2>/dev/null | tail -10
exit 1
