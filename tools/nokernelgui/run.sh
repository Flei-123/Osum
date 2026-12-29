#!/usr/bin/env bash
. "$(dirname "${BASH_SOURCE[0]}")/../lib/brand-env.sh"
# SPDX-License-Identifier: GPL-2.0-only
# tools/nokernelgui/run.sh -- guided GUI install without any reachable kernel image (live root without
# /boot/osum.mb, no kernel module, no stick): account name typed, Install clicked, dialogs confirmed. The run must fail
# at the kernel search, and a later tab click (view rebuild) must NOT turn the failure into "done" (Surface, 10.12.:
# build_status counted every finished run as done). No 'now' mode: that mode ends the installer after the run.
# Observed through the fuiscene text trace ("wlib: text ... t=<text>").
# Counter-proof: the build before the fix (NOKERNELGUI_OLD_REF) draws the done text after the same click.
# Run under heavy: /root/jarvis/bin/heavy bash tools/nokernelgui/run.sh   (NEW=/OLD=<usbimg build dir> reuse builds)
set -uo pipefail
cd "$(dirname "$0")/../.."
export BOOT_KERNEL_COPY=0
. tools/lib/qemu.sh
. tools/lib/instgui.sh
OUT=$(mktemp -d); INSTGUI_QP=""
trap 'summary_guard; kill $INSTGUI_QP 2>/dev/null; rm -rf "$OUT"' EXIT
. tools/lib/summary.sh; summary_begin NOKERNELGUI
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
. tools/lib/firnenv.sh
. tools/lib/oldtree.sh
DONE_TEXT="t=Fertig. ${BRAND_PRODUCT} liegt auf der Platte."
TAB_BESIDE_NTH=2
INSTGUI_SOCK="$OUT/mon.sock"
INSTGUI_TMP=$OUT

build() {
    mkdir -p "$2"
    ( cd "$1" && bash tools/usbimg/build.sh "$2" > "$2.log" 2>&1 )
}

stop_case() { kill $INSTGUI_QP 2>/dev/null; wait $INSTGUI_QP 2>/dev/null; INSTGUI_QP=""; }

# Boots the build, installs through the GUI (fails: no kernel), clicks the beside tab; serial log stays in $2.
run_case() {
    local bau=$1 disk="$OUT/disk.img"
    INSTGUI_SER=$2
    rm -f "$INSTGUI_SER" "$INSTGUI_SOCK" "$disk"; : > "$INSTGUI_SER"
    dd if=/dev/null of="$disk" bs=1M seek=2048 2>/dev/null
    timeout 900 $QEMU_X86 -m 1024 -kernel "$bau/osum.mb" -initrd "$bau/root.img" \
        -append "modfs osum vfs gfx wm wig wmhold wmdauer wighalt=3000 nosched noproc nofs lang=de uiscale=1 wigapp=/bin/installer" \
        -serial "file:$INSTGUI_SER" -display none -no-reboot -monitor "unix:$INSTGUI_SOCK,server,nowait" \
        -device VGA,edid=on,xres=1280,yres=800,vgamem_mb=32 \
        -drive "file=$disk,format=raw,if=ide,index=0" > "$INSTGUI_SER.qemu" 2>&1 &
    INSTGUI_QP=$!
    instgui_wait '^installer: ready' 300 || { echo "        installer window did not come up"; stop_case; return; }
    sleep 4
    instgui_install gate
    instgui_wait '^installer: \(done\|ERROR\|reason=\)' 300
    sleep 3
    instgui_clean | wc -l > "$INSTGUI_SER.mark"
    instgui_click "$(instgui_rect "$INSTGUI_KIND_TAB" "$TAB_BESIDE_NTH")"
    instgui_wait '^installer: gone=1' 30
    sleep 3
    stop_case
}
log_of() { tr -d '\000' < "$1"; }
after_click() { log_of "$1" | tail -n +"$(cat "$1.mark" 2>/dev/null || echo 1)"; }

NEW=${NEW:-$OUT/new}
OLD=${OLD:-$OUT/old}
if [ ! -f "$NEW/osum.mb" ]; then build "$PWD" "$NEW" || { echo "NOKERNELGUI: build failed"; tail -n 5 "$NEW.log"; exit 1; }; fi
if [ ! -f "$OLD/osum.mb" ]; then
    mkdir -p "$OUT/oldsrc"
    old_tree "${NOKERNELGUI_OLD_REF:-cb923f03a}" "$OUT/oldsrc"
    firnenv_prepare_old_tree "$OUT/oldsrc"
    build "$OUT/oldsrc" "$OLD" || { echo "NOKERNELGUI: old build failed"; tail -n 5 "$OLD.log"; exit 1; }
fi

echo "== 1. guided GUI install, no kernel anywhere: run fails, tab click keeps the failure =="
run_case "$NEW" "$OUT/s1.txt"
log_of "$OUT/s1.txt" | grep -a '^installer: \(ask\|reason\|ERROR\|done\|gone\)' | tail -n 6 | sed 's/^/        /'
log_of "$OUT/s1.txt" | grep -a '^installer: account ks=' | tail -n 1 | grep -aq 'go=1' && ok "account typed, install button on" || bad "account typing not registered"
log_of "$OUT/s1.txt" | grep -aq '^installer: reason=' && ok "run failed with a reason" || bad "no failure reason reported"
log_of "$OUT/s1.txt" | grep -aq '^installer: done' && bad "installer reported done without a kernel" || ok "no done report"
log_of "$OUT/s1.txt" | grep -aq '^installer: gone=1' && ok "beside tab clicked (view rebuilt)" || bad "tab click not registered"
after_click "$OUT/s1.txt" | grep -aqF "$DONE_TEXT" && bad "status shows the done text after the tab click" || ok "no done text after the tab click"
log_of "$OUT/s1.txt" | grep -aqF "$DONE_TEXT" && bad "done text drawn at some point" || ok "done text never drawn"

echo "== 2. counter-proof: build before the fix =="
run_case "$OLD" "$OUT/s2.txt"
log_of "$OUT/s2.txt" | grep -aq '^installer: gone=1' && ok "old build: beside tab clicked" || bad "old build: tab click not registered"
after_click "$OUT/s2.txt" | grep -aqF "$DONE_TEXT" && ok "old build shows the done text after the click (bug reproduced)" \
    || bad "old build: no done text after the click"

summary_emit "$pass" "$fail"
[ "$fail" = 0 ]
