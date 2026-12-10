#!/usr/bin/env bash
. "$(dirname "${BASH_SOURCE[0]}")/../lib/brand-env.sh"
# SPDX-License-Identifier: GPL-2.0-only
# tools/nokernelstatus/run.sh -- GUI installer run without any reachable kernel image (live root without
# /boot/osum.mb, no kernel module, no stick): the run fails at the kernel search, and a later tab click (view
# rebuild) must NOT turn the failure line into "done" (Surface, 10.12.: build_status counted finished == 2 as done).
# Observed through the fuiscene text trace ("wlib: text ... t=<text>"), which the old build prints as well.
# Counter-proof: the build before the fix (NOKERNELSTATUS_OLD_REF) shows the done text after the same click.
# Run under heavy: /root/jarvis/bin/heavy bash tools/nokernelstatus/run.sh   (NEW=/OLD=<usbimg build dir> reuse builds)
set -uo pipefail
cd "$(dirname "$0")/../.."
export BOOT_KERNEL_COPY=0
. tools/lib/qemu.sh
OUT=$(mktemp -d); QP=""
trap 'kill $QP 2>/dev/null; rm -rf "$OUT"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
. tools/lib/firnenv.sh
DONE_TEXT="t=Fertig. ${BRAND_PRODUCT} liegt auf der Platte."
# Window origin of the wig app inside the 1280x800 screen (same offsets as tools/install/guistick.sh).
WIN_X=42
WIN_Y=62
# The installer reports its rects once at start (rect id = scene node index, not the key); kind 7 = tab,
# in order whole / beside / reuse.
TAB_KIND=7
TAB_BESIDE_NTH=2

build() {
    mkdir -p "$2"
    ( cd "$1" && bash tools/usbimg/build.sh "$2" > "$2.log" 2>&1 )
}
clean() { tr -d '\000' < "$1"; }
nth_rect_center() {
    clean "$1" | grep -aoE "installer: rect id=[0-9]+ kind=$2 x=[0-9]+ y=[0-9]+ w=[0-9]+ h=[0-9]+" | sed -n "$3p" \
        | awk -v ox="$WIN_X" -v oy="$WIN_Y" '{ split($5,a,"="); split($6,b,"="); split($7,c,"="); split($8,d,"="); printf "%d,%d", ox + a[2] + c[2]/2, oy + b[2] + d[2]/2 }'
}
wait_for() {
    local ser=$1 pat=$2 limit=$3 i=0
    while [ $i -lt $((limit * 2)) ]; do
        clean "$ser" 2>/dev/null | grep -aq "$pat" && return 0
        kill -0 "$QP" 2>/dev/null || return 1
        sleep 0.5; i=$((i + 1))
    done
    return 1
}

# Runs the failing install, clicks the beside tab, leaves the serial log in $2.
run_case() {
    local bau=$1 ser=$2 sock="$OUT/mon.sock" disk="$OUT/disk.img"
    rm -f "$ser" "$sock" "$disk"; : > "$ser"
    dd if=/dev/null of="$disk" bs=1M seek=2048 2>/dev/null
    timeout 900 $QEMU_X86 -m 1024 -kernel "$bau/osum.mb" -initrd "$bau/root.img" \
        -append "modfs osum vfs gfx wm wig wmhold wmdauer wighalt=3000 nosched noproc nofs lang=de uiscale=1 wigapp=/bin/installer,now,account=gate,password=gatepw12" \
        -serial "file:$ser" -display none -no-reboot -monitor "unix:$sock,server,nowait" \
        -device VGA,edid=on,xres=1280,yres=800,vgamem_mb=32 \
        -drive "file=$disk,format=raw,if=ide,index=0" > "$ser.qemu" 2>&1 &
    QP=$!
    wait_for "$ser" '^installer: \(done\|ERROR\|reason=\)' 300
    sleep 3
    local at
    at=$(nth_rect_center "$ser" "$TAB_KIND" "$TAB_BESIDE_NTH")
    clean "$ser" | wc -l > "$ser.mark"
    if [ -n "$at" ]; then
        python3 tools/themestore/click.py "$at" > "$OUT/c.txt"
        python3 tools/wm/monitor.py "$sock" "$OUT/c.txt" > "$OUT/c.log" 2>&1
        wait_for "$ser" '^installer: gone=1' 30
        sleep 3
    else
        echo "        no tab rect in the serial log"
    fi
    kill $QP 2>/dev/null; wait $QP 2>/dev/null; QP=""
}
after_click() { clean "$1" | tail -n +"$(cat "$1.mark")"; }

NEW=${NEW:-$OUT/new}
OLD=${OLD:-$OUT/old}
if [ ! -f "$NEW/osum.mb" ]; then build "$PWD" "$NEW" || { echo "NOKERNELSTATUS: build failed"; tail -n 5 "$NEW.log"; exit 1; }; fi
if [ ! -f "$OLD/osum.mb" ]; then
    mkdir -p "$OUT/oldsrc"
    git archive "${NOKERNELSTATUS_OLD_REF:-cb923f03a}" | tar -x -C "$OUT/oldsrc"
    firnenv_prepare_old_tree "$OUT/oldsrc"
    build "$OUT/oldsrc" "$OLD" || { echo "NOKERNELSTATUS: old build failed"; tail -n 5 "$OLD.log"; exit 1; }
fi

echo "== 1. no kernel anywhere: run fails, tab click keeps the failure =="
run_case "$NEW" "$OUT/s1.txt"
clean "$OUT/s1.txt" | grep -a '^installer: \(reason\|ERROR\|done\|gone\)' | tail -n 4 | sed 's/^/        /'
clean "$OUT/s1.txt" | grep -aq '^installer: reason=' && ok "run failed with a reason" || bad "no failure reason reported"
clean "$OUT/s1.txt" | grep -aq '^installer: done' && bad "installer reported done without a kernel" || ok "no done report"
clean "$OUT/s1.txt" | grep -aq '^installer: gone=1' && ok "beside tab clicked (view rebuilt)" || bad "tab click not registered"
after_click "$OUT/s1.txt" | grep -aqF "$DONE_TEXT" && bad "status shows the done text after the tab click" || ok "no done text after the tab click"
clean "$OUT/s1.txt" | grep -aqF "$DONE_TEXT" && bad "done text drawn at some point" || ok "done text never drawn"

echo "== 2. counter-proof: build before the fix =="
run_case "$OLD" "$OUT/s2.txt"
clean "$OUT/s2.txt" | grep -aq '^installer: gone=1' && ok "old build: beside tab clicked" || bad "old build: tab click not registered"
after_click "$OUT/s2.txt" | grep -aqF "$DONE_TEXT" && ok "old build shows the done text after the click (bug reproduced)" || bad "old build: no done text after the click"

echo "NOKERNELSTATUS: $pass passed, $fail failed"
[ "$fail" = 0 ]
