#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/radscale/run.sh -- corner radii keep their size in POINTS at interface scale 1, 2 and 3.
#
#   /root/jarvis/bin/heavy bash tools/radscale/run.sh
#
# Boots the installer (tools/alltag/build.sh, uitrace) at scale 1/2/3 and checks the
# `fuiscene: table-sel` line: theme radii 4 pt (button, field) / 8 pt (panel, window), the
# selected row painted with 4 pt in pixels, and that row's corner pixels in the picture.
# COUNTER-PROOF: the scale-3 run from a copy where kernel/user/fuib.fi copies the already
# scaled uitheme.metric() into fUi (the bug that turned every row into a pill) must fail.
set -uo pipefail
cd "$(dirname "$0")/../.."
D=$(mktemp -d); CP="$D/counter"
cleanup() { git worktree remove --force "$CP" >/dev/null 2>&1; rm -rf "$D"; }
trap cleanup EXIT
pass=0; fail=0
TARGET_MIB=8192   # sparse empty target disk, large enough to be offered
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }

# shoot <tree> <outdir> <scale> <resolution>
shoot() {
    mkdir -p "$2"
    dd if=/dev/null of="$2.target" bs=1M seek="$TARGET_MIB" count=0 status=none
    # The default program list has no installer (desk: start ... pid=0); hold=no keeps the
    # desktop running until the trace line says a selected row was painted. The installer only
    # lists AHCI/NVMe targets (the IDE boot disk is not one), so an empty AHCI disk gives the
    # disk table its preselected row.
    (cd "$1" && bash tools/alltag/build.sh "$2" mode=light res="$4" uiscale="$3" uitrace=yes hold=no \
        "progs=desktop taskbar installer" "waitfor=fuiscene: table-sel" warten=3 \
        "qemu=-device ich9-ahci,id=ahci0 -drive if=none,id=hd0,file=$2.target,format=raw -device ide-hd,drive=hd0,bus=ahci0.0" \
        extra="wigapp=/bin/installer") > "$2.log" 2>&1
}

# judge <outdir> -> counts OK/FAIL lines of check.py into the totals
judge() {
    python3 -I tools/radscale/check.py "$1/serial.txt" "$1/desktop.png" > "$1.check" 2>&1
    grep '^INFO' "$1.check" | cut -c1-200 | sed 's/^/        /'
    while IFS= read -r line; do
        case "$line" in
            OK\ *) ok "${line#OK }" ;;
            FAIL\ *) bad "${line#FAIL }" ;;
            *) bad "check.py: $line" ;;
        esac
    done < <(grep -v '^INFO' "$1.check")
}

for run in "1 1280x800" "2 2560x1600" "3 2496x1664"; do
    set -- $run
    echo "== scale $1 ($2) =="
    shoot "$(pwd)" "$D/s$1" "$1" "$2"
    judge "$D/s$1"
done

echo "== counter-proof: fuib copies the scaled metric() radii (old bug), scale 3 =="
git worktree add --detach -q "$CP" HEAD
sed -i 's/unscaled_metric(uitheme\.M_RADIUS_/uitheme.metric(uitheme.M_RADIUS_/' "$CP/kernel/user/fuib.fi"
if grep -q 'unscaled_metric(uitheme.M_RADIUS_' "$CP/kernel/user/fuib.fi" || ! grep -q 'uitheme.metric(uitheme.M_RADIUS_BUTTON)' "$CP/kernel/user/fuib.fi"; then
    bad "counter-proof patch did not apply"
else
    shoot "$CP" "$D/old" 3 2496x1664
    python3 -I tools/radscale/check.py "$D/old/serial.txt" "$D/old/desktop.png" > "$D/old.check" 2>&1
    nred=$(grep -c '^FAIL' "$D/old.check")
    grep '^FAIL' "$D/old.check" | head -n 4 | cut -c1-160 | sed 's/^/        /'
    [ "$nred" -ge 3 ] && ok "counter-proof: old radius copy fails $nred checks (the gate measures the fix)" \
        || bad "counter-proof: old radius copy fails only $nred checks"
fi
echo "RADSCALE: $pass passed, $fail failed"
[ "$fail" = 0 ]
