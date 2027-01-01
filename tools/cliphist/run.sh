#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/cliphist/run.sh -- D-015: Win+V opens the clipboard history popup (/bin/cliphist), a row puts its entry on top again.
# One desktop boot (QEMU usb-kbd, keys via QMP, every step waits for its serial line):
#   Win+R `cliphist put alpha beta gamma` -> three bus entries
#   Win+V -> rows gamma beta alpha; Tab+Enter picks beta -> the bus head is beta
#   Win+V -> ring n=4 but 3 rows (the older beta is not shown twice); key 3 picks alpha
#   Win+V -> Down+Enter picks row 1; Win+V -> Esc closes without a pick
#   `cliphist putimg` adds a landscape, a portrait and a damaged PNG: previews on screen in the right shape.
#   A second Win+V (Win+R) closes the open popup instead of opening another one.
# COUNTER-PROBE: a copy of HEAD without previews and without the single-popup lock must turn those checks red.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
ROOT=$(pwd)
export FIRNLIB="$ROOT/lib"
OUT=${1:-$(mktemp -d)}
[ -n "${1:-}" ] || trap 'rm -rf "$OUT"' EXIT
mkdir -p "$OUT"
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
has() { grep -qaF -- "$2" "$1" 2>/dev/null && ok "$3" || bad "$3 -- '$2' missing"; }
hasnt() { grep -qaF -- "$2" "$1" 2>/dev/null && bad "$3 -- '$2' present" || ok "$3"; }
fact() { [ "$(grep -a "^$2=" "$1" 2>/dev/null | tail -1 | cut -d= -f2)" = 1 ] && ok "$3" || bad "$3 ($2 != 1)"; }
command -v qemu-system-x86_64 >/dev/null 2>&1 || { echo "CLIPHIST: skipped, no qemu"; exit 0; }

python3 tools/cliphist/fixtures.py "$OUT" || exit 1
PICS="xdir=/tmp xfile=/red.png=$OUT/red.png xfile=/green.png=$OUT/green.png xfile=/bad.png=$OUT/bad.png"

run_tree() { # tree out progs timeout
    mkdir -p "$2"
    ( cd "$1" && firnenv_prepare_old_tree . >/dev/null 2>&1
      ALLTAGBUILD="$2.build" bash tools/alltag/build.sh "$2" kbd=no warten=1 uitrace=yes \
        extra="modfs osum wmshell wmdauer usb hidgen" hold=no waitfor="eingabe: ber=" progs="$3" $PICS \
        qemu="-device qemu-xhci -device usb-kbd -qmp unix:$2/qmp.sock,server,nowait" \
        hook="python3 $ROOT/tools/cliphist/drive.py $2/qmp.sock $2/serial.txt $2 $4" ) > "$2.log" 2>&1
}

echo "== 1. new tree: Win+V -> history popup =="
run_tree "$ROOT" "$OUT/new" "desktop taskbar launcher settings theme explorer sh echo ls cat runbox cliphist" 60 \
    || { bad "build/run failed"; tail -n 15 "$OUT/new.log"; exit 1; }
S="$OUT/new/serial.txt"; F="$OUT/new/scenes.txt"
has "$S" "hk: super+v" "Win+V latched"
has "$S" "taskbar: hk start /apps/cliphist.osp/start" "Win+V starts the cliphist bundle"
fact "$F" seed "three entries put through the Run dialog"
fact "$F" open1 "popup opens"
fact "$F" ring3 "ring holds 3, 3 rows shown"
fact "$F" rows1 "rows newest first: gamma, beta, alpha"
fact "$F" pick_beta "Tab + Enter picks row 1 (beta)"
fact "$F" head_beta "the bus head is now beta (what Ctrl+V pastes)"
fact "$F" closed1 "the window closes after a pick"
fact "$F" open2 "popup opens again"
fact "$F" ring4 "ring holds 4 (beta twice), 3 rows shown"
fact "$F" rows2 "rows: beta, gamma, alpha (no duplicate)"
fact "$F" pick_digit "key 3 picks row 2 (alpha)"
fact "$F" head_alpha "the bus head is now alpha"
fact "$F" open3 "popup opens a third time"
fact "$F" pick_down "Down + Enter picks row 1"
fact "$F" open4 "popup opens a fourth time"
fact "$F" esc_nopick "Esc closes without a pick"
fact "$F" seed_img "three picture entries (one damaged)"
fact "$F" thumbs "previews are loaded after the window is up"
fact "$F" thumb_bad "a damaged PNG gives no preview and no crash"
fact "$F" red_drawn "the landscape preview is on the screen"
fact "$F" green_drawn "the portrait preview is on the screen"
fact "$F" red_aspect "landscape keeps 16:10"
fact "$F" green_aspect "portrait keeps 1:3"
fact "$F" second_closes "a second Win+V closes the open popup"
fact "$F" no_second_window "no second window comes up"
fact "$F" window_gone "nothing of the popup stays on the screen"
fact "$F" third_opens "a third Win+V opens it again"
fact "$F" pick_right "Right + Enter picks the neighbour tile"
fact "$F" run_toggle "a second Win+R closes the Run dialog"

echo
echo "== 2. COUNTER-PROBE: no previews, no single-popup lock =="
MT="$OUT/mutant"
git worktree add -q --detach "$MT" HEAD || exit 1
sed -i 's/if clipitems.is_image(i) \&\& clipthumb.pixels(i) != 0 {/if false {/' "$MT/kernel/user/cliphist/cliptile.fi"
sed -i 's/^fn claim(name: u64) -> bool {$/fn claim(name: u64) -> bool {\n    if name != 0 {\n        return true\n    }/' "$MT/kernel/user/popupsingle.fi"
run_tree "$MT" "$OUT/mut" "desktop taskbar launcher settings theme explorer sh echo ls cat runbox cliphist" 60 \
    || { bad "mutant build/run failed"; tail -n 8 "$OUT/mut.log"; }
git worktree remove --force "$MT" >/dev/null 2>&1
M="$OUT/mut/scenes.txt"
for f in red_drawn green_drawn second_closes no_second_window; do
    grep -qx "$f=0" "$M" 2>/dev/null && ok "mutant: $f goes red" || bad "mutant: $f did not go red"
done

echo
echo "== CLIPHIST: $pass green, $fail red =="
[ "$fail" -eq 0 ]
