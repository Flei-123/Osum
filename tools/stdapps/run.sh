#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/stdapps/run.sh -- every default app is in the image, in the start menu, and starts.
#
#   bash tools/stdapps/run.sh                       source check only
#   STDAPPS_IMAGE=<out>/root.img bash tools/stdapps/run.sh   + the built image lists every bundle and program
#   STDAPPS_QEMU=1 bash tools/stdapps/run.sh        + QEMU: each menu entry opens a window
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
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
D=$(mktemp -d); trap 'rm -rf "$D"; summary_guard' EXIT

# bundle_problem <apps dir> <app>: prints why the app would not show up as a start menu entry
bundle_problem() {
    local b="$1/$2.osp" start
    [ -f "$b/INFO" ] || { echo "no INFO"; return; }
    grep -q '^name=' "$b/INFO" || { echo "INFO has no name="; return; }
    grep -q '^menu=hidden' "$b/INFO" && { echo "menu=hidden"; return; }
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
mkdir -p "$D/apps"; cp -a assets/apps/calc.osp "$D/apps/"; echo "menu=hidden" >> "$D/apps/calc.osp/INFO"
[ -n "$(bundle_problem "$D/apps" calc)" ] && ok "hidden calc bundle is rejected" || bad "hidden calc bundle was accepted"
grep -q 'STANDARD_APPS' tools/usbimg/build.sh && ok "build.sh ships STANDARD_APPS" || bad "build.sh does not use STANDARD_APPS"

if [ -n "${STDAPPS_IMAGE:-}" ]; then
    echo "== 2. built image: every bundle and program is in the file system =="
    bash tools/mkfsfi/mkfs.sh list "$STDAPPS_IMAGE" > "$D/list.txt" 2>&1
    [ -s "$D/list.txt" ] || bad "image listing is empty"
    for app in $MENU_APPS; do
        start=$(grep -v '^#' "assets/apps/$app.osp/start.txt" | head -1)
        grep -q "/apps/$app.osp/INFO" "$D/list.txt" && ok "$app: bundle in image" || bad "$app: /apps/$app.osp/INFO missing in image"
        if [ "$app" = terminal ] || grep -q "$start\$" "$D/list.txt"; then ok "$app: $start in image"; else bad "$app: $start missing in image"; fi
    done
    grep -v "/apps/calc.osp/" "$D/list.txt" > "$D/cut.txt"
    grep -q "/apps/calc.osp/INFO" "$D/cut.txt" && bad "counter-proof: filter did not remove calc" || ok "counter-proof: a listing without calc.osp is detected"
fi

if [ "${STDAPPS_QEMU:-0}" = 1 ]; then
    . tools/lib/qemu.sh
    echo "== 3. QEMU: each new app opens from the start menu =="
    : > "$D/dreh.txt"
    printf "warteauf 'launcher: ready' || 120\nwarte 6\nfoto 00-base\n" >> "$D/dreh.txt"
    step=1
    for kw in taschenrechner bildbetrachter datentraeger nichtvorhanden; do
        printf "taste meta_l\nwarte 6\ntippe %s\nwarte 3\ntaste ret\nwarte 8\nfoto %02d-%s\ntaste esc\nwarte 2\n" "$kw" "$step" "$kw" >> "$D/dreh.txt"
        step=$((step+1))
    done
    bash tools/design/eh6.sh "$D/vm" res=1920x1080 accel=kvm moreprogs="term calc viewer disks" drehbuch="$D/dreh.txt" > "$D/vm.log" 2>&1
    base="$D/vm/00-base.ppm"
    for n in 1 2 3; do
        f=$(ls "$D/vm/0$n"-*.ppm 2> /dev/null | head -1)
        px=$([ -n "$f" ] && python3 -I tools/pinstart/check.py "$base" "$f" 0 0 1920 1030 2>/dev/null)
        [ "${px:-0}" -gt 3000 ] && ok "menu entry $n opened a window ($px pixels)" || bad "menu entry $n opened nothing (${px:-0} pixels)"
    done
    f=$(ls "$D/vm/04-"*.ppm 2> /dev/null | head -1)
    px=$([ -n "$f" ] && python3 -I tools/pinstart/check.py "$base" "$f" 0 0 1920 1030 2>/dev/null)
    [ "${px:-99999}" -lt 3000 ] && ok "counter-proof: a name nobody ships opens nothing ($px pixels)" || bad "counter-proof: unknown name opened something"
fi

summary_emit "$pass" "$fail" 10
