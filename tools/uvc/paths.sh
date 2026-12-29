#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/uvc/paths.sh -- gate "uvcpaths": the camera has ONE stream start path and ONE ring refill path (static check, no QEMU).
#   bash tools/uvc/paths.sh
# MEASURES: PROBE/COMMIT, endpoint retune and SET_INTERFACE to a streaming setting are called from uvstream.start_controlled only;
#   the bind (usbuvc.fi) never streams; the bind-time capture and the old per-bind retune module are gone;
#   the isoc ring is refilled by the USB completion path (usbbind.service) only, never by readers, poll or the idle loop.
# CONTROL RUNS: a copy of the driver with a second caller / a bind-time stream turns every rule red.
set -uo pipefail
HERE="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$HERE"
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
# rule results of check_tree: "PASS <text>" / "FAIL <text>" lines, so a control run can be inspected without counting
pass_line() { echo "PASS $1"; }
fail_line() { echo "FAIL $1"; }

UVC=kernel/drv/video/uvc
BIND=kernel/usb/usb/usbuvc.fi

# count_calls <dir> <regex>: lines in the camera driver and bind that match, definitions and comments excluded
count_calls() {
    grep -rEh -- "$2" "$1/$UVC" "$1/$BIND" "$1/kernel/drv/video/v4l2" "$1/kernel/init/bootv4l2.fi" 2>/dev/null \
        | grep -Ev '^\s*(//|fn )' | wc -l
}

# rule <want> <got> <text>: one rule result
rule() {
    [ "$2" -eq "$1" ] && pass_line "$3" || fail_line "$3 (got $2, want $1)"
}

check_tree() {
    local root=$1
    rule 1 "$(count_calls "$root" 'uvgrab\.negotiate_frame\(')" "PROBE/COMMIT has one caller"
    rule 1 "$(count_calls "$root" 'uvctx\.retune\(')" "endpoint retune has one caller"
    rule 1 "$(count_calls "$root" 'uvgrab\.set_alt\(state, (alt|[1-9])')" "a streaming alt setting is selected in one place"
    rule 0 "$(grep -Ev '^\s*//' "$root/$BIND" | grep -Ec 'uvgrab\.(set_alt|negotiate|capture|queue_slot)|uvstream\.start|isoc_queue')" "the bind does not stream"
    rule 0 "$(ls "$root/kernel/usb/usb/usbuvcctx.fi" 2>/dev/null | wc -l)" "the per-bind retune module is gone"
    rule 0 "$(grep -rEl 'fn capture\(' "$root/$UVC" | wc -l)" "no bind-time capture function"
    rule 1 "$(grep -rEh 'uvstream\.pump' "$root/kernel" --include='*.fi' | grep -Evc '^\s*//')" "the ring has one refill caller"
    rule 1 "$(grep -Ec '^\s*uvstream\.pump\(state\)' "$root/kernel/usb/usb/usbbind.fi")" "that caller is the USB completion path"
}

check_tree "$HERE" > "$T/tree.out"
while read -r verdict text; do
    [ "$verdict" = PASS ] && ok "$text" || bad "$text"
done < "$T/tree.out"

# negative controls: copies that break one rule each
mutate() {
    local name=$1 file=$2 line=$3
    mkdir -p "$T/$name"
    tar -C "$HERE" --exclude=.git -cf - kernel/drv/video kernel/usb/usb/usbuvc.fi kernel/usb/usb/usbbind.fi kernel/init/bootv4l2.fi | tar -C "$T/$name" -xf -
    printf '%s\n' "$line" >> "$T/$name/$file"
}
mutate second_start "$UVC/uvstream.fi" '    let _x: bool = uvgrab.negotiate_frame(state, 0)'
mutate second_retune "$UVC/uvstream.fi" '    let _y: bool = uvctx.retune(state, 0)'
mutate bind_stream "$BIND" '    uvgrab.set_alt(state, 0)'
mutate reader_refill kernel/drv/video/v4l2/v4l2dev.fi '    uvstream.pump(state)'
for m in second_start second_retune bind_stream reader_refill; do
    check_tree "$T/$m" > "$T/$m.out"
    if grep -q '^FAIL' "$T/$m.out"; then
        ok "control $m: turns red"
    else
        bad "control $m: stayed green"
    fi
done
echo "uvcpaths: $pass ok, $fail fail"
[ "$fail" -eq 0 ]
