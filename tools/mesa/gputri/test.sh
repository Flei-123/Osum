#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate gputri: the M7 measurement program (Vulkan path) on the host against lavapipe. It must refuse a software
# renderer, pass the pixel comparison when software is allowed, and fail it for an injected colour error.
# The OpenGL path needs a render node: tools/mesa/gputri/virgl.sh runs it in QEMU.
set -uo pipefail
cd "$(dirname "$0")/../../.."
. tools/lib/summary.sh; summary_begin GPUTRI
. tools/lib/tmpdir.sh
. compat/linuxkpi/drmobjs.sh
D=$(mktemp -d); osum_tmp_guard "" "$D"; trap 'rm -rf "$D"; summary_guard' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
fin() { summary_emit "$pass" "$fail" 8; [ "$fail" = 0 ]; exit; }
LVP=${LVP_ICD:-/usr/share/vulkan/icd.d/lvp_icd.x86_64.json}

[ -f "$LVP" ] && ok "lavapipe ICD present" || { bad "no lavapipe ICD at $LVP"; fin; }
tree=$(lkpi_drm_tree "$D" 2> "$D/fetch.txt") || { bad "fetch the pinned uapi headers"; tail -3 "$D/fetch.txt"; fin; }
EXTRA_CFLAGS="-idirafter $tree/include/uapi -D__user=" sh tools/mesa/gputri/build.sh "$D/t_gputri" nogl > "$D/cc.txt" 2>&1 \
    && ok "host build (Vulkan path, warnings are errors)" || { bad "host build"; head -8 "$D/cc.txt"; fin; }

# case <name> <expected exit> <expected line> <args...>
probe() {
    local name=$1 want=$2 line=$3 rc
    shift 3
    VK_DRIVER_FILES="$LVP" timeout 60 "$D/t_gputri" vk --node /dev/null "$@" > "$D/$name.txt" 2>&1; rc=$?
    [ $rc -eq "$want" ] && ok "$name: exit $rc" || bad "$name: exit $rc, expected $want"
    grep -qaE -- "$line" "$D/$name.txt" && ok "$name: $(grep -aE -- "$line" "$D/$name.txt" | head -1)" \
        || { bad "$name: no line '$line'"; cat "$D/$name.txt"; }
}
probe strict 3 "vk_hardware FAIL software renderer"
probe software 0 "vk_samples PASS 100/100" --allow-software
probe injected 1 "vk_samples FAIL" --allow-software --inject-fault
fin
