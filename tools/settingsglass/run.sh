#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/settingsglass/run.sh -- Settings wears the glass look and nothing of the old page drawing is left (r2191).
#   bash tools/settingsglass/run.sh        (host only, ~20 s; KEEP=<dir> keeps the pictures)
set -uo pipefail
cd "$(dirname "$0")/../.."
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
T=${KEEP:-$(mktemp -d)}
[ -n "${KEEP:-}" ] || trap 'rm -rf "$T"' EXIT
mkdir -p "$T"
CHECK="python3 -I tools/settingsglass/check.py"
RUN="bash tools/settingspreview/run.sh"

$CHECK sources . && ok "no old page drawing left" || bad "old page drawing"

$RUN 24 mode=dark res=1920x1080 out="$T/dark" > "$T/dark.log" 2>&1 || cat "$T/dark.log"
$RUN 24 mode=dark res=800x600 out="$T/low" > "$T/low.log" 2>&1 || cat "$T/low.log"
$RUN 1 mode=dark res=1920x1080 scale=1.5 out="$T/scaled" > "$T/scaled.log" 2>&1 || cat "$T/scaled.log"
$CHECK pictures "$T/dark/page-24.png" "$T/low/page-24.png" "$T/scaled/page-1.png" && ok "plates of rows, window inside the screen" || bad "look in the pictures"
$RUN 24 mode=dark res=1920x1080 scale=1.25 lang=de out="$T/shape" > "$T/shape.log" 2>&1 || cat "$T/shape.log"
$CHECK shape "$T/shape/page-24.png" && ok "square header, whole first letters" || bad "shape of the page elements"
for r in "" 8 20; do
    $RUN 0 mode=dark res=1280x800 ${r:+radius=$r} out="$T/radius$r" > "$T/radius$r.log" 2>&1 || cat "$T/radius$r.log"
done
$CHECK radius "$T/radius/page-0.png" "$T/radius8/page-0.png" "$T/radius20/page-0.png" \
    && ok "the corner radius reaches the page, the default look stays" || bad "corner radius"
grep -ha 'fuiscene: page sheet:' "$T"/*/page-*.log && bad "the style sheet has errors" || ok "the style sheets load clean"

echo "== counter-proofs =="
mkdir -p "$T/mutant/kernel/user"
cp -r kernel/user/settings kernel/user/settings.fi "$T/mutant/kernel/user/"
echo 'fn search_bar(col: usize) {}' >> "$T/mutant/kernel/user/settings/setbuild.fi"
$CHECK sources "$T/mutant" >/dev/null && bad "a returned search row goes unnoticed" || ok "a returned search row is red"
python3 -I -c 'import sys; from PIL import Image; Image.new("RGB", (1920, 1080), (20, 20, 20)).save(sys.argv[1])' "$T/flat.png"
$CHECK pictures "$T/flat.png" "$T/flat.png" "$T/flat.png" >/dev/null && bad "a flat picture passes" || ok "a flat picture is red"

# A tree of links with one real file: the stylesheet without the rule that squares the page elements.
mkdir -p "$T/round"
cp -as "$PWD"/{kernel,lib,tools,etc,assets,locale,editions,pakete,firn.toolchain} "$T/round/"
sed '/^box { border-radius: 0; }$/d' kernel/user/fuiscene/page/glass.fss > "$T/glass.fss"
mv -f "$T/glass.fss" "$T/round/kernel/user/fuiscene/page/glass.fss"
SETTINGSPREVIEW_CACHE="$T/round-cache" bash "$T/round/tools/settingspreview/run.sh" 24 mode=dark res=1920x1080 scale=1.25 \
    lang=de out="$T/round-out" > "$T/round.log" 2>&1 || cat "$T/round.log"
if [ ! -s "$T/round-out/page-24.png" ]; then
    bad "counter-proof: the mutant tree rendered nothing"
elif $CHECK shape "$T/round-out/page-24.png" >/dev/null; then
    bad "rounded page elements go unnoticed"
else
    ok "rounded page elements are red"
fi

printf '\nsettingsglass: %d pass, %d fail\n' "$pass" "$fail"
[ "$fail" = 0 ]
