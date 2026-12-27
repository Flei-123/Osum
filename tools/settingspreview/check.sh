#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/settingspreview/check.sh -- gate for the host preview of Settings (no QEMU, ~10 s).
#   1. three pages render to PNG at the size the app opens (1180x680 on a 1280x800 screen) with real content
#   2. dark mode is darker than light mode
#   3. the grey text look matches the QEMU guest: no colour fringes on text (lcd mode must have them)
#   4. a directory listing is sorted like the image's (the Colour scheme list of page 0 against a crop of the QEMU picture)
#   5. every page of the pagemap renders (one PNG each), none fails
#   6. slider values below the scrolled pane stay hidden (page 16 has some there): the footer stays untouched
# Counter-proof of check 3: text=lcd must turn it red.
set -uo pipefail
cd "$(dirname "$0")/../.."
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
RUN="bash tools/settingspreview/run.sh"
PY="python3 -I"

$RUN 0 1 out="$T/light" > "$T/light.log" 2>&1 && ok "light pages rendered" || { bad "light pages rendered"; cat "$T/light.log"; }
$RUN 1 mode=dark out="$T/dark" > "$T/dark.log" 2>&1 && ok "dark page rendered" || { bad "dark page rendered"; cat "$T/dark.log"; }
$RUN 1 text=lcd out="$T/lcd" > "$T/lcd.log" 2>&1

# stats <png> -> "<width>x<height> <mean luminance> <share of coloured text pixels>"
stats() { $PY -c '
import sys
import numpy as np
from PIL import Image
a = np.asarray(Image.open(sys.argv[1]).convert("RGB"), dtype=np.int16)
lum = a.mean()
fringe = (a.max(axis=2) - a.min(axis=2) > 40)[:, 240:].mean() * 100
print("%dx%d %.1f %.3f" % (a.shape[1], a.shape[0], lum, fringe))' "$1"; }

read -r size light_lum grey_fringe <<< "$(stats "$T/light/page-1.png")"
read -r _ dark_lum _ <<< "$(stats "$T/dark/page-1.png")"
read -r _ _ lcd_fringe <<< "$(stats "$T/lcd/page-1.png")"
[ "$size" = 1180x680 ] && ok "window size $size" || bad "window size $size"
awk -v l="$light_lum" -v d="$dark_lum" 'BEGIN{exit !(d < l - 50)}' && ok "dark ($dark_lum) darker than light ($light_lum)" || bad "dark ($dark_lum) vs light ($light_lum)"
awk -v g="$grey_fringe" -v c="$lcd_fringe" 'BEGIN{exit !(g < 0.5 && c > g * 4)}' && ok "grey text has no colour fringes ($grey_fringe% vs lcd $lcd_fringe%)" || bad "text look (grey $grey_fringe%, lcd $lcd_fringe%)"

# page 0: the scheme list (contrast, day, midnight, night; the live scheme "day" highlighted) must look like the QEMU
# guest's: the reference is a 200x100 crop of the QEMU picture of the Personalization page (tools/settingsui, window offset 21,37),
# found at 312,464 of the preview. Up to 4 pixels may differ: the rounded corner of the list.
ref=tools/settingspreview/reference/page-0-schemes.png
$PY -c '
import sys
import numpy as np
from PIL import Image
a = np.asarray(Image.open(sys.argv[1]).convert("RGB").crop((312, 464, 512, 564)), dtype=np.int16)
b = np.asarray(Image.open(sys.argv[2]).convert("RGB"), dtype=np.int16)
sys.exit(0 if (np.abs(a - b).max(axis=2) > 8).sum() <= 4 else 1)' "$T/light/page-0.png" "$ref" && ok "scheme list sorted like the image" || bad "scheme list differs from the QEMU reference"

$RUN all out="$T/all" > "$T/all.log" 2>&1 && ok "all pages rendered" || { bad "all pages rendered"; tail -3 "$T/all.log"; }
n=$(ls "$T/all"/page-*.png 2>/dev/null | wc -l)
want=$(awk '/^page /{print $2}' kernel/user/settings.d/settings.pagemap | sort -un | wc -l)
[ "$n" -ge "$want" ] && ok "$n pictures" || bad "only $n pictures of $want"

# The footer of the scrolled page 16 must be the footer of a page that never scrolls (24).
$PY -c '
import sys
from PIL import Image, ImageChops
def foot(path):
    return Image.open(path).convert("RGB").crop((340, 647, 1160, 679))
sys.exit(1 if ImageChops.difference(foot(sys.argv[1]), foot(sys.argv[2])).getbbox() else 0)' "$T/all/page-16.png" "$T/all/page-24.png" && ok "slider values stay inside the scrolled pane" || bad "something is painted over the status bar"

printf '\nsettingspreview: %d pass, %d fail\n' "$pass" "$fail"
[ "$fail" = 0 ]
