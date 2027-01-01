#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/settingspreview/firstframe.sh -- gate: the FIRST picture Settings presents is already laid out completely.
# Every page is rendered twice by the host preview: stopped at the first picture and after the app went quiet. Scroll panes
# and list rows learn their size while being drawn; a first picture made of those placeholders differs by thousands of
# pixels. Compared are the navigation pane of every page (its content does not change after startup) and the whole start
# page of the app (other pages add rows once their device state arrives). COUNTER-PROOF: a copy of the tree whose painter skips the settling redraw must differ.
set -uo pipefail
cd "$(dirname "$0")/../.."
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
T=$(mktemp -d)
painter=kernel/user/fuiscene/fsframe.fi
cp "$painter" "$T/fsframe.keep"
trap 'cp "$T/fsframe.keep" "$painter"; rm -rf "$T"' EXIT
# differing pixels that a blinking caret or a fading row may cause
MAX_PX=${FIRSTFRAME_MAX_PX:-3000}

differing() { # dir-a dir-b -> "<worst page> <pixels>"
    python3 -I -c '
import glob, os, sys
import numpy as np
from PIL import Image
NAV_W = 296
worst = ("none", -1)
for a in glob.glob(sys.argv[1] + "/page-*.png"):
    name = os.path.basename(a)
    x = np.asarray(Image.open(a).convert("RGB"), dtype=np.int16)
    y = np.asarray(Image.open(sys.argv[2] + "/" + name).convert("RGB"), dtype=np.int16)
    if name != "page-0.png":
        x, y = x[:, :NAV_W], y[:, :NAV_W]
    n = int((np.abs(x - y).max(axis=2) > 8).sum()) if x.shape == y.shape else x.shape[0] * x.shape[1]
    if n > worst[1]:
        worst = (name, n)
print(*worst)' "$1" "$2"
}
render() { # out-name pages...
    local out=$T/$1; shift
    bash tools/settingspreview/run.sh "$@" out="$out" > "$out.log" 2>&1
}

render settled all || { bad "settled pages render"; tail -5 "$T/settled.log"; }
OSUMRUN_FIRST_FRAME=1 render first all || { bad "first pictures render"; tail -5 "$T/first.log"; }
read -r page px <<< "$(differing "$T/first" "$T/settled")"
[ "$px" -ge 0 ] && [ "$px" -le "$MAX_PX" ] && ok "first picture is the settled one (worst $page: $px px)" || bad "first picture differs on $page: $px px (max $MAX_PX)"

sed -i 's/if fscore.take_request() {/if false \&\& fscore.take_request() {/' "$painter"
OSUMRUN_FIRST_FRAME=1 render mutant 0 3 || bad "mutant renders"
read -r _ mpx <<< "$(differing "$T/mutant" "$T/settled")"
[ "$mpx" -gt "$MAX_PX" ] && ok "counter-proof: without the redraw the first picture differs ($mpx px)" || bad "counter-proof stayed green ($mpx px)"

printf '\nfirstframe: %d pass, %d fail\n' "$pass" "$fail"
[ "$fail" = 0 ]
