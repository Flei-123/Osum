#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/wayland/zcmutant.sh <usrc copy> <A|B> -- puts the savings of the zero-copy work back in a copy of kernel/user
# (counter-proof of zerocopy.sh). Every edit is checked: a pattern that no longer matches fails the script, so the
# mutant cannot silently turn into the unchanged tree.
#   A: damage collapses to one bounding box, frame callbacks every 1 ms, hidden windows get their callbacks, a picture
#      with alpha is blended row by row even where it is opaque
#   B: every band is its own composing blit
set -eu
dir=${1:?usrc copy}
kind=${2:?A or B}

patch_line() { # file, sed expression, grep pattern that must hold afterwards
    sed -i "$2" "$dir/$1"
    grep -q -- "$3" "$dir/$1" || { echo "mutant pattern missing: $1 $3" >&2; exit 1; }
    echo "$1: $3"
}

case "$kind" in
A)
    patch_line wl_damage.fi 's/^const MAX_RECTS: u64 = 4$/const MAX_RECTS: u64 = 1/' '^const MAX_RECTS: u64 = 1$'
    patch_line wl_frame.fi 's/^const FRAME_INTERVAL_MS: u64 = 16$/const FRAME_INTERVAL_MS: u64 = 1/' '^const FRAME_INTERVAL_MS: u64 = 1$'
    patch_line wayd/wd_present.fi 's/return ulib.sys(wd_wmcall.WM_INFO, win, wd_wmcall.WI_HIDDEN, 0) == 1/return ulib.sys(wd_wmcall.WM_INFO, win, wd_wmcall.WI_HIDDEN, 0) == 77/' 'WI_HIDDEN, 0) == 77'
    patch_line wayd/wd_alphablit.fi 's/^        if copyable {$/        if false {/' '^        if false {$'
    ;;
B)
    patch_line wl_blit.fi 's/^const BLIT_DEFER: u64 = 1 << 32$/const BLIT_DEFER: u64 = 0/' '^const BLIT_DEFER: u64 = 0$'
    ;;
*) echo "unknown mutant $kind" >&2; exit 1 ;;
esac
