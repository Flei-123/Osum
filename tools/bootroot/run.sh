#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
#   STICK_IMG=<new stick> [OLD_STICK_IMG=<stick built before /proc/bootroot>] [CASES="1 2 3"] bash tools/bootroot/run.sh
set -uo pipefail
cd "$(dirname "$0")/../.."
STICK_IMG=${STICK_IMG:?STICK_IMG = stick image built from this tree}
OLD_STICK_IMG=${OLD_STICK_IMG:-}
CASES=${CASES:-1 2 3 4 5}
LATE_MIN_MS=${LATE_MIN_MS:-8000}
GIVE_UP_MIN_MS=${GIVE_UP_MIN_MS:-29000}
WRONG_GUID=00112233445566778899aabbccddeeff
. tools/stickroot/lib.sh

dump() { LC_ALL=C awk '/^bootroot want /{f=1} f && !/^(bootroot want|search |dev[0-9]|  |hc |store |usbdev |truncated)/{f=0} f' "$D/ser.txt"; }
dump_has() { dump | grep -aqE "$1"; }
dump_num() { dump | grep -ao "$1[0-9]*" | head -1 | tr -dc 0-9; }
want_guid() { dump | sed -n 's/^bootroot want //p' | head -1; }

prepend_cmdline_word() { # image word
    local f
    for f in osboot.cfg limine.conf boot/limine.conf; do
        mcopy -i "$1@@$ESP_OFFSET" "::/$f" "$D/cfg"
        sed -i -E "s/^([[:space:]]*cmdline:? )/\\1$2 /" "$D/cfg"
        mcopy -o -i "$1@@$ESP_OFFSET" "$D/cfg" "::/$f"
    done
}

show_dump() { dump | sed 's/^/    | /'; }

case1() {
    echo "== 1. normal stick: search found, device line with the matching partition marked =="
    boot found "$STICK_IMG" none
    mounted && ok "root mounted" || bad "no root"
    dump_has '^search found t=' && ok "state found" || bad "state not found"
    dump_has '^dev0 usb [0-9a-f]{4}:[0-9a-f]{4} blk=[0-9]+ at=[0-9]+ms scheme=gpt parts=2' && ok "usb device with ids, GPT, 2 partitions" || bad "device line wrong"
    dump_has '^  why=ok match=yes mount=mounted' && ok "match yes, mounted" || bad "result line wrong"
    local want; want=$(want_guid)
    dump | grep -aq "^  p[0-9] $want <==" && ok "partition with the wanted GUID marked" || bad "wanted GUID not marked"
    dump_has '^hc xHCI .* init=ok' && ok "xHCI listed with init=ok" || bad "no xHCI line"
    show_dump; stop case1
}

case2() {
    echo "== 2. stick GUIDs differ from the cmdline GUID: not found, devices listed without a match =="
    cp "$STICK_IMG" "$D/wrongguid.img"
    prepend_cmdline_word "$D/wrongguid.img" "bootpart=$WRONG_GUID"
    boot wrongguid "$D/wrongguid.img" none
    dump_has '^search not-found t=' && ok "state not-found" || bad "state not not-found"
    local ms; ms=$(dump | sed -n 's/^search not-found t=\([0-9]*\)ms.*/\1/p' | head -1)
    [ "${ms:-0}" -ge "$GIVE_UP_MIN_MS" ] && ok "gave up after ${ms} ms" || bad "gave up too early (${ms:-?} ms)"
    dump_has '^dev0 usb .* parts=2' && ok "stick seen with 2 partitions" || bad "stick not listed"
    dump_has '^  why=ok match=no mount=-' && ok "match no" || bad "result line wrong"
    dump | grep -aq '<==' && bad "a partition is marked although none matches" || ok "no partition marked"
    local want; want=$(want_guid)
    [ "$want" = "$WRONG_GUID" ] && ok "kernel searched for the planted GUID" || bad "kernel searched for $want"
    saw 'using the RAM copy' && ok "RAM copy took over" || bad "no RAM copy"
    show_dump; stop case2
}

case3() {
    echo "== 3. stick reports ${RETURN_SECS} s late: first-seen time shows the delay =="
    boot late "$STICK_IMG" late
    dump_has '^search found t=' && ok "state found" || bad "state not found"
    local first; first=$(dump_num ' first=')
    [ "${first:-0}" -ge "$LATE_MIN_MS" ] && ok "first usb storage after ${first} ms" || bad "first time too early (${first:-none})"
    show_dump; stop case3
}

case4() {
    echo "== 4. stick never comes back: no device, controllers still listed =="
    boot gone "$STICK_IMG" gone
    dump_has '^search not-found t=' && ok "state not-found" || bad "state not not-found"
    dump_has '^search .* msc max=0' && ok "no usb storage ever" || bad "msc max not 0"
    dump | grep -aq '^dev0' && bad "a device line exists" || ok "no device line"
    dump_has '^hc xHCI .* init=ok' && ok "xHCI present and initialised" || bad "no xHCI line"
    show_dump; stop case4
}

case5() {
    echo "== 5. counter-proof: the stick before /proc/bootroot prints no dump =="
    [ -n "$OLD_STICK_IMG" ] || { echo "  (OLD_STICK_IMG not set)"; return; }
    boot old "$OLD_STICK_IMG" none
    dump_has '^bootroot want ' && bad "old stick printed a dump" || ok "old stick has no dump"
    stop case5
}

for n in 1 2 3 4 5; do use_case $n && case$n; done
echo "BOOTROOT: $pass ok, $fail fail"
[ "$fail" = 0 ]
