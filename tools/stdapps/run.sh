#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/stdapps/run.sh -- the delivered image offers exactly the programs of tools/pkginv/plan.tsv.
#
#   bash tools/stdapps/run.sh                       source check: the bundles the delivered image would get
#   STDAPPS_IMAGE=<public out>/root.img bash tools/stdapps/run.sh   + the bundles of the built public image
#   STDAPPS_QEMU=1 STDAPPS_STICK=<osum-usb.img> bash tools/stdapps/run.sh   + QEMU boots the stick: each fixed app opens
#   COUNTER-PROOF: one more visible program / a missing fixed program / a name nobody ships must FAIL.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/summary.sh
summary_begin STDAPPS
trap summary_guard EXIT
. tools/usbimg/progs.sh
. tools/usbimg/presets.sh
# A fresh window repaints far more than the clock and the resource widgets (~1000 pixels).
MIN_NEW_WINDOW_PX=3000
SCREEN_W=1024
TASKBAR_Y=720
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
D=$(mktemp -d); trap 'rm -rf "$D"; summary_guard' EXIT

PLAN=tools/pkginv/plan.py
DELIVERED=$(python3 $PLAN enduser-progs $DEFAULT_PROGS)

# laid <program...>: the app bundles the image build would lay for this program set
laid() {
    python3 tools/k15/bundle.py assets/apps "$D/bundles" "nur=$*" | sed -nE 's#^/apps/(.*)\.osp/INFO=.*#\1#p'
}

echo "== 1. source: the delivered program set against the plan =="
laid $DELIVERED > "$D/bundles.txt"
python3 $PLAN check-bundles $(cat "$D/bundles.txt") && ok "start menu of the delivered image matches the plan" || bad "start menu differs from the plan"
for app in explorer settings terminal store certus; do
    grep -qx "$app" "$D/bundles.txt" && ok "$app: fixed program is laid" || bad "$app: fixed program missing"
done
for prog in desktop term store certus; do
    [[ " $DELIVERED " == *" $prog "* ]] && ok "$prog: program is built" || bad "$prog: program not in the delivered set"
done
bash tools/store/gen-storelist.sh --check && ok "the Store list is generated from the plan" || bad "lib/store/storelist.fi is stale"

mkdir -p "$D/certus" && echo "firn 9.9.9" > "$D/certus/firn.toolchain"
pin=$(env -u FIRN_VERSION -u CERTUS_FIRNC FIRNC=/system/firnc CERTUS_REPO="$D/certus" bash -c '. tools/certus/toolchain.sh; echo "${FIRN_VERSION:-none} ${FIRNC:-own}"')
[ "$pin" = "9.9.9 own" ] && grep -q 'tools/certus/toolchain.sh' tools/certus/ensure.sh && grep -q 'tools/certus/toolchain.sh' kernel/user/certus/build.sh \
    && ok "Certus compiles with its own Firn pin" || bad "Certus would be compiled with the system tree's Firn ($pin)"

echo "== 1b. counter-proofs =="
if python3 $PLAN check-bundles $(laid $DELIVERED calc) > "$D/extra.txt" 2>&1; then bad "a seventh visible program was accepted"; else
    ok "a seventh visible program is rejected: $(head -1 "$D/extra.txt")"; fi
without=$(printf '%s\n' $DELIVERED | grep -vx certus)
if python3 $PLAN check-bundles $(laid $without) > "$D/missing.txt" 2>&1; then bad "an image without Certus was accepted"; else
    ok "a missing fixed program is rejected: $(head -1 "$D/missing.txt")"; fi

if [ -n "${STDAPPS_IMAGE:-}" ]; then
    echo "== 2. built public image =="
    bash tools/mkfsfi/mkfs.sh list "$STDAPPS_IMAGE" > "$D/list.txt" 2>&1
    # preinstalled packages are not part of the delivered program set, exactly as in tools/usbimg/build.sh
    bash tools/pkginv/bundles.sh "$D/list.txt" $(preset_default universal) > "$D/image.txt"
    [ -s "$D/image.txt" ] && python3 $PLAN check-bundles $(cat "$D/image.txt") && ok "image start menu matches the plan" || bad "image start menu differs from the plan"
    for prog in calc nedit pdfview vplay; do
        grep -q "^/bin/$prog " "$D/list.txt" && bad "$prog: Store program is in the image" || ok "$prog: not in the image"
    done
fi

if [ "${STDAPPS_QEMU:-0}" = 1 ]; then
    echo "== 3. QEMU: the built stick boots and each fixed app opens from the start menu =="
    [ -f "${STDAPPS_STICK:-}" ] || { bad "STDAPPS_STICK=<osum-usb.img> is required for the QEMU part"; summary_emit "$pass" "$fail" 10; exit 1; }
    . tools/stdapps/boot.sh
    stdapps_boot_and_open "$STDAPPS_STICK" "$D/vm" "explorer settings terminal store certus zzznothing" > "$D/vm.log" 2>&1
    tail -n 3 "$D/vm.log"
    [ -n "${STDAPPS_KEEP:-}" ] && { mkdir -p "$STDAPPS_KEEP"; cp "$D"/vm/*.ppm "$D/vm/serial.txt" "$STDAPPS_KEEP/" 2> /dev/null; }
    prev="$D/vm/00-base.ppm"
    for kw in explorer settings terminal store certus; do
        px=$(python3 -I tools/pinstart/check.py "$prev" "$D/vm/$kw.ppm" 0 0 "$SCREEN_W" "$TASKBAR_Y" 2> /dev/null)
        [ "${px:-0}" -gt "$MIN_NEW_WINDOW_PX" ] && ok "menu entry '$kw' opened a window ($px pixels)" || bad "menu entry '$kw' opened nothing (${px:-0} pixels)"
        prev="$D/vm/$kw.ppm"
    done
    px=$(python3 -I tools/pinstart/check.py "$prev" "$D/vm/zzznothing.ppm" 0 0 "$SCREEN_W" "$TASKBAR_Y" 2> /dev/null)
    [ "${px:-99999}" -le "$MIN_NEW_WINDOW_PX" ] && ok "counter-proof: a name nobody ships opens nothing ($px pixels)" || bad "counter-proof: unknown name opened something ($px pixels)"
fi

summary_emit "$pass" "$fail" 10
