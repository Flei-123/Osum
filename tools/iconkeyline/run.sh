#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/iconkeyline/run.sh -- app icons share one keyline grid: ink centre within 1 px of the tile centre and a bounding-box
# area per form class (round / square / wide / tall) inside a narrow band, at 72, 64 and 44 px.
# Counter-proof: the same bundles baked without the keyline step must fail on the terminal and the folder.
#   /root/jarvis/bin/heavy bash tools/iconkeyline/run.sh
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
D=$(mktemp -d); trap 'rm -rf "$D"' EXIT
pass=0; fail=0
ok()  { echo "  OK    $*"; pass=$((pass+1)); }
bad() { echo "  FAIL  $*"; fail=$((fail+1)); }
export FIRNLIB="$ROOT/lib"
. tools/lib/firnenv.sh
"$FIRNC" --profile=app tools/svg/bake.fi -o "$D/bake" > "$D/bake.log" 2>&1 || { bad "baker build"; exit 1; }

python3 -I tools/iconkeyline/check.py "$ROOT" > "$D/new.txt" 2>&1
tail -n 1 "$D/new.txt"
grep -q ' 0 failed' "$D/new.txt" && ok "committed bundles sit on the keyline grid" || { bad "committed bundles off the grid"; grep FAIL "$D/new.txt" | head -n 10; }

mkdir -p "$D/old/tools/svg" "$D/old/assets/icons" "$D/old/pakete" "$D/old/assets/pkgicons"
cp tools/svg/apps.tsv tools/svg/mkapps.py "$D/old/tools/svg/"
printf 'def normalize(text):\n    return text, None\n' > "$D/old/tools/svg/keyline.py"
cp -r assets/icons/brand assets/icons/app "$D/old/assets/icons/"; cp -r assets/apps "$D/old/assets/apps"; cp -r assets/pkgicons/. "$D/old/assets/pkgicons/"
for d in jarvismini xremote fvviewer mail; do cp -r pakete/$d "$D/old/pakete/"; done
python3 -I "$D/old/tools/svg/mkapps.py" "$D/old" "$D/bake" > "$D/old.log" 2>&1 || bad "baseline rebake"
python3 -I tools/iconkeyline/check.py "$D/old" > "$D/oldcheck.txt" 2>&1
tail -n 1 "$D/oldcheck.txt"
n=$(grep -c '^FAIL' "$D/oldcheck.txt")
[ "$n" -ge 10 ] && ok "counter-proof: unnormalised bake fails $n checks" || bad "counter-proof: only $n failures without the keyline step"
for app in terminal explorer; do
  grep -q "^FAIL $app" "$D/oldcheck.txt" && ok "counter-proof: unnormalised $app is flagged" || bad "counter-proof: $app not flagged"
done
echo "ICONKEYLINE: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
