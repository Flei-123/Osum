#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/wayland/zcmutant.sh <usrc copy> <A|B|C> -- puts the savings of the zero-copy work back in a copy of kernel/user
# (counter-proof of zerocopy.sh). Every edit is checked: a pattern that no longer matches fails the script, so the
# mutant cannot silently turn into the unchanged tree.
#   A: damage collapses to one bounding box, frame callbacks every 1 ms, hidden windows get their callbacks
#   B: every band is its own composing blit
#   C: a blended layer is shaded pixel by pixel, no plain rows copied as blocks
set -eu
dir=${1:?usrc copy}
kind=${2:?A, B or C}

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
    ;;
B)
    patch_line wayd/wd_paint.fi 's/wl_blit.blit_deferred(/wl_blit.blit(/' 'wl_blit.blit(win, x0, y0, x1 - x0'
    ;;
C)
    patch_line wayd/wd_paint.fi 's/return wl_subvis.opaque_run(row + x \* 4, end - x)/return 0 * x/' 'return 0 [*] x$'
    ;;
*) echo "unknown mutant $kind" >&2; exit 1 ;;
esac
