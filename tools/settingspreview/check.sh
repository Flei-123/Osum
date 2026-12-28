#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/settingspreview/check.sh -- gate for the host preview of Settings (no QEMU, ~10 s).
#   1. three pages render to PNG at the size the app opens (1180x680 on a 1280x800 screen) with real content
#   2. dark mode is darker than light mode
#   3. the grey text look matches the QEMU guest: no colour fringes on text (lcd mode must have them)
#   4. a directory listing is sorted like the image's (the Colour scheme list of page 7 against a kept crop)
#   5. every page of the pagemap renders (one PNG each), none fails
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

$RUN 1 7 out="$T/light" > "$T/light.log" 2>&1 && ok "light pages rendered" || { bad "light pages rendered"; cat "$T/light.log"; }
$RUN 1 mode=dark out="$T/dark" > "$T/dark.log" 2>&1 && ok "dark page rendered" || { bad "dark page rendered"; cat "$T/dark.log"; }
$RUN 1 text=lcd out="$T/lcd" > "$T/lcd.log" 2>&1

# stats <png> -> "<width>x<height> <mean luminance> <share of coloured text pixels>"
stats() { $PY -c '
import sys
import numpy as np
from PIL import Image
a = np.asarray(Image.open(sys.argv[1]).convert("RGB"), dtype=np.int16)
lum = a.mean()
fringe = (np.ptp(a[160:560, 400:780], axis=2) > 60).mean() * 100  # titles and notes of the rows, no controls
print("%dx%d %.1f %.3f" % (a.shape[1], a.shape[0], lum, fringe))' "$1"; }

read -r size light_lum grey_fringe <<< "$(stats "$T/light/page-1.png")"
read -r _ dark_lum _ <<< "$(stats "$T/dark/page-1.png")"
read -r _ _ lcd_fringe <<< "$(stats "$T/lcd/page-1.png")"
[ "$size" = 1180x680 ] && ok "window size $size" || bad "window size $size"
awk -v l="$light_lum" -v d="$dark_lum" 'BEGIN{exit !(d < l - 50)}' && ok "dark ($dark_lum) darker than light ($light_lum)" || bad "dark ($dark_lum) vs light ($light_lum)"
awk -v g="$grey_fringe" -v c="$lcd_fringe" 'BEGIN{exit !(g < 0.5 && c > g * 4)}' && ok "grey text has no colour fringes ($grey_fringe% vs lcd $lcd_fringe%)" || bad "text look (grey $grey_fringe%, lcd $lcd_fringe%)"

# page 7: the scheme list (contrast, day, midnight, night; the live scheme "day" highlighted) in the order the image has.
# Up to 4 pixels may differ: the rounded corner of the list.
ref=tools/settingspreview/reference/page-7-schemes.png
$PY -c '
import sys
import numpy as np
from PIL import Image
a = np.asarray(Image.open(sys.argv[1]).convert("RGB").crop((350, 436, 550, 546)), dtype=np.int16)
b = np.asarray(Image.open(sys.argv[2]).convert("RGB"), dtype=np.int16)
sys.exit(0 if (np.abs(a - b).max(axis=2) > 8).sum() <= 4 else 1)' "$T/light/page-7.png" "$ref" && ok "scheme list sorted like the image" || bad "scheme list differs from the reference"

$RUN all out="$T/all" > "$T/all.log" 2>&1 && ok "all pages rendered" || { bad "all pages rendered"; tail -3 "$T/all.log"; }
n=$(ls "$T/all"/page-*.png 2>/dev/null | wc -l)
want=$(awk '/^page /{print $2}' kernel/user/settings.d/settings.pagemap | sort -un | wc -l)
[ "$n" -ge "$want" ] && ok "$n pictures" || bad "only $n pictures of $want"

printf '\nsettingspreview: %d pass, %d fail\n' "$pass" "$fail"
[ "$fail" = 0 ]
