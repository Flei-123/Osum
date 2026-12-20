#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/stdapps/run.sh -- every default app is in the image, in the start menu, and starts.
#
#   bash tools/stdapps/run.sh                       source check only
#   STDAPPS_IMAGE=<out>/root.img bash tools/stdapps/run.sh   + the built image lists every bundle and program
#   STDAPPS_QEMU=1 STDAPPS_STICK=<osum-usb.img> bash tools/stdapps/run.sh   + QEMU boots the real stick: each menu entry opens a window
#   COUNTER-PROOF (each part): a hidden bundle / a missing image file / a menu search for a name nobody ships must FAIL.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/summary.sh
summary_begin STDAPPS
trap summary_guard EXIT
. tools/usbimg/stdapps.sh
# snip is a hidden helper (the screenshot key starts it), so it is not part of the menu list.
BASE_APPS="explorer settings store taskmgr terminal trashbin editor pdfview vplay"
MENU_APPS="$BASE_APPS $STANDARD_APPS"
# A fresh window repaints far more than the clock and the resource widgets (~1000 pixels).
MIN_NEW_WINDOW_PX=3000
SCREEN_W=1024
TASKBAR_Y=720
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
D=$(mktemp -d); trap 'rm -rf "$D"; summary_guard' EXIT

# bundle_problem <apps dir> <app>: prints why the app would not show up as a start menu entry
bundle_problem() {
    local b="$1/$2.osp" start
    [ -f "$b/INFO" ] || { echo "no INFO"; return; }
    grep -q '^name=' "$b/INFO" || { echo "INFO has no name="; return; }
    grep -q '^role=\(system\|handler\|runtime\)' "$b/INFO" && { echo "role not app"; return; }
    start=$(grep -v '^#' "$b/start.txt" 2>/dev/null | head -1)
    [ -n "$start" ] || { echo "start.txt names no program"; return; }
    [ -f "kernel/user/$(basename "$start").fi" ] || [ "$(basename "$start")" = sh ] || { echo "no source for $start"; return; }
    ls "$b"/symbol* > /dev/null 2>&1 || echo "no symbol"
}

echo "== 1. source: bundle, INFO, start program, symbol =="
for app in $MENU_APPS; do
    why=$(bundle_problem assets/apps "$app")
    [ -z "$why" ] && ok "$app: shippable start menu entry" || bad "$app: $why"
done
echo "== 1b. counter-proof: a hidden bundle is caught =="
mkdir -p "$D/apps"; cp -a assets/apps/calc.osp "$D/apps/"; echo "role=system" >> "$D/apps/calc.osp/INFO"
[ -n "$(bundle_problem "$D/apps" calc)" ] && ok "hidden calc bundle is rejected" || bad "hidden calc bundle was accepted"
grep -q 'STANDARD_APPS' tools/usbimg/build.sh && ok "build.sh ships STANDARD_APPS" || bad "build.sh does not use STANDARD_APPS"

if [ -n "${STDAPPS_IMAGE:-}" ]; then
    echo "== 2. built image: every bundle and program is in the file system =="
    bash tools/mkfsfi/mkfs.sh list "$STDAPPS_IMAGE" > "$D/list.txt" 2>&1
    [ -s "$D/list.txt" ] || bad "image listing is empty"
    for app in $MENU_APPS; do
        start=$(grep -v '^#' "assets/apps/$app.osp/start.txt" | head -1)
        grep -q "^/apps/$app.osp/INFO " "$D/list.txt" && ok "$app: bundle in image" || bad "$app: /apps/$app.osp/INFO missing in image"
        if [ "$app" = terminal ] || grep -q "^$start [0-9]" "$D/list.txt"; then ok "$app: $start in image"; else bad "$app: $start missing in image"; fi
    done
    grep -v "/apps/calc.osp/" "$D/list.txt" > "$D/cut.txt"
    grep -q "^/apps/calc.osp/INFO " "$D/cut.txt" && bad "counter-proof: filter did not remove calc" || ok "counter-proof: a listing without calc.osp is detected"
    grep -v "^/bin/calc " "$D/list.txt" > "$D/cut.txt"
    grep -q "^/bin/calc [0-9]" "$D/cut.txt" && bad "counter-proof: filter did not remove /bin/calc" || ok "counter-proof: a listing without /bin/calc is detected"
fi

if [ "${STDAPPS_QEMU:-0}" = 1 ]; then
    echo "== 3. QEMU: the built stick boots and each new app opens from the start menu =="
    [ -f "${STDAPPS_STICK:-}" ] || { bad "STDAPPS_STICK=<osum-usb.img> is required for the QEMU part"; summary_emit "$pass" "$fail" 10; exit 1; }
    . tools/stdapps/boot.sh
    stdapps_boot_and_open "$STDAPPS_STICK" "$D/vm" "calc viewer disks zzznothing" > "$D/vm.log" 2>&1
    tail -n 3 "$D/vm.log"
    [ -n "${STDAPPS_KEEP:-}" ] && { mkdir -p "$STDAPPS_KEEP"; cp "$D"/vm/*.ppm "$D/vm/serial.txt" "$STDAPPS_KEEP/" 2> /dev/null; }
    prev="$D/vm/00-base.ppm"
    for kw in calc viewer disks; do
        px=$(python3 -I tools/pinstart/check.py "$prev" "$D/vm/$kw.ppm" 0 0 "$SCREEN_W" "$TASKBAR_Y" 2> /dev/null)
        [ "${px:-0}" -gt "$MIN_NEW_WINDOW_PX" ] && ok "menu entry '$kw' opened a window ($px pixels)" || bad "menu entry '$kw' opened nothing (${px:-0} pixels)"
        prev="$D/vm/$kw.ppm"
    done
    px=$(python3 -I tools/pinstart/check.py "$prev" "$D/vm/zzznothing.ppm" 0 0 "$SCREEN_W" "$TASKBAR_Y" 2> /dev/null)
    [ "${px:-99999}" -le "$MIN_NEW_WINDOW_PX" ] && ok "counter-proof: a name nobody ships opens nothing ($px pixels)" || bad "counter-proof: unknown name opened something ($px pixels)"
fi

summary_emit "$pass" "$fail" 10
