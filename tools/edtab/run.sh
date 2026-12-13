#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/edtab/run.sh -- Editor Tab key: Tab indents inside the text field, Shift+Tab outdents, the field corners carry no red
# focus marks. Keys + click through QMP, facts from screenshots (drive.py). COUNTER-PROOF: the same driver on a tree where the
# editor does not opt in (accepts_tab) -- Tab then moves the focus and the caret does not move.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
ROOT=$(pwd)
export FIRNLIB="$ROOT/lib"
OUT=${1:-$(mktemp -d)}
. tools/lib/tmpdir.sh
osum_tmp_guard "${1:-}" "$OUT"
mkdir -p "$OUT"
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
command -v qemu-system-x86_64 >/dev/null 2>&1 || { echo "EDTAB: skipped, no qemu"; exit 0; }
python3 -c "import PIL" 2>/dev/null || { echo "EDTAB: skipped, Pillow missing"; exit 0; }
PROBE="$OUT/probe.txt"
printf 'line one\nline two\n' > "$PROBE"

run_tree() { # tree out
    mkdir -p "$2"
    ( cd "$1" && ALLTAGBUILD="$2.build" bash tools/alltag/build.sh "$2" progs="desktop taskbar nedit sh echo ls cat" kbd=no warten=1 \
        extra="modfs osum wmshell wmdauer usb hidgen wigapp=/bin/nedit,/probe.fi" hold=no waitfor="nedit: tab" "xfile=/probe.fi=$PROBE" \
        qemu="-device qemu-xhci -device usb-kbd -device usb-tablet -qmp unix:$2/qmp.sock,server,nowait" \
        hook="python3 $ROOT/tools/edtab/drive.py $2/qmp.sock \$SOCK $2/serial.txt $2" ) > "$2.log" 2>&1
}
fact() { sed -n "s/^$2=//p" "$1/scenes.txt" 2>/dev/null | tail -1; }

echo "== 1. this tree =="
run_tree "$ROOT" "$OUT/new" || true
N="$OUT/new"
[ -s "$N/scenes.txt" ] || { bad "driver wrote no scenes.txt"; tail -15 "$N.log"; echo "== EDTAB: $pass green, $fail red =="; exit 1; }
DX=$(fact $N tab_caret_dx)
[ "$DX" -ge 20 ] 2>/dev/null && ok "Tab in the text field moves the caret right by $DX px (indent)" || bad "Tab: caret moved '$DX' px (want >= 20)"
BX=$(fact $N btab_caret_dx)
[ "$BX" -le -20 ] 2>/dev/null && ok "Shift+Tab moves it back by $BX px (outdent)" || bad "Shift+Tab: caret moved '$BX' px (want <= -20)"
RC=$(fact $N red_corner_px)
[ "$RC" = 0 ] && ok "no red pixels in the four field corners after the click" || bad "red pixels in the field corners: '$RC'"

echo "== 2. COUNTER-PROOF: editor without accepts_tab =="
MUT="$OUT/mutant"
if git worktree add -q --detach "$MUT" HEAD > /dev/null 2>&1 \
    && sed -i '/fuiscene.editor_accepts_tab(K_ED, true)/d' "$MUT/kernel/user/nedit.fi" \
    && ! git -C "$MUT" diff --quiet; then
    run_tree "$MUT" "$OUT/old" || true
    MX=$(fact "$OUT/old" tab_caret_dx)
    [ "$MX" -lt 20 ] 2>/dev/null && ok "mutant: Tab does not indent ($MX px), the focus moved instead" || bad "mutant: Tab still indents ('$MX')"
else
    bad "COUNTER-PROOF: could not build the mutant tree"
fi
git worktree remove --force "$MUT" > /dev/null 2>&1
echo
echo "== EDTAB: $pass green, $fail red =="
[ "$fail" -eq 0 ]
