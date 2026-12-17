#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Start menu detail panel (right of the result list): it shows the row under the list cursor and follows it.
# Two QEMU runs: the real launcher, and a mutant whose main loop never calls lndetail.follow().
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
TMPD=$(mktemp -d)
cleanup() { git worktree remove --force "$TMPD/mut" > /dev/null 2>&1; rm -rf "$TMPD"; }
trap cleanup EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }

make_bundle() { # make_bundle <dir> <name> <info> <keys> <start>
    local d="$TMPD/apps/$1.osp"
    cp -a assets/apps/trashbin.osp "$d"
    sed -i -e "s|^name=.*|name=$2|" -e "s|^info=.*|info=$3|" -e "s|^keys=.*|keys=$4|" -e "s|^id=.*|id=com.test.$1|" "$d/INFO"
    printf '%s\n' "$5" > "$d/start.txt"
}

mkdir -p "$TMPD/apps" "$TMPD/files"
for keep in explorer settings; do cp -a assets/apps/$keep.osp "$TMPD/apps/"; done
make_bundle terminal "Terminal" "A command prompt with a shell" "terminal,shell" /bin/edit
make_bundle termite "Termite Notes" "Notes about termites" "termite" /bin/edit
printf 'x\n' > "$TMPD/files/zzqq-file.txt"
MKFS_EXTRA="/data/ /var/ /data/zzqq-file.txt=$TMPD/files/zzqq-file.txt@0644"

git worktree add --detach "$TMPD/mut" HEAD > /dev/null 2>&1 || { bad "mutant worktree"; echo "STARTDETAIL: $pass passed, $fail failed"; exit 1; }
python3 -I - "$TMPD/mut" <<'PY'
import sys
path = sys.argv[1] + "/kernel/user/launcher.fi"
text = open(path, "rb").read()
call = b"        lndetail.follow()\n"
assert text.count(call) == 1
open(path, "wb").write(text.replace(call, b""))
PY

run_tree() { # run_tree <tree> <name>
    ( cd "$1" && APPS_DIR="$TMPD/apps" EH_MKFS_EXTRA="$MKFS_EXTRA" DESIGNBUILD="$TMPD/build-$2" \
        bash tools/design/eh6.sh "$TMPD/$2" res=1920x1080 accel=kvm tafel=nein \
        drehbuch="$ROOT/tools/startdetail/script.txt" > "$TMPD/$2.log" 2>&1 )
}
echo "== two runs in parallel: real launcher, mutant without follow =="
run_tree "$ROOT" new &
P1=$!
run_tree "$TMPD/mut" mut &
P2=$!
wait $P1 $P2

if [ -n "${STARTDETAIL_SHOTS:-}" ]; then
    mkdir -p "$STARTDETAIL_SHOTS"
    cp "$TMPD"/new/*.ppm "$STARTDETAIL_SHOTS/" 2>/dev/null
    cp "$TMPD/new/serial.txt" "$STARTDETAIL_SHOTS/serial.txt" 2>/dev/null
fi

S="$TMPD/new/serial.txt"
M="$TMPD/mut/serial.txt"
[ -s "$S" ] || { bad "no serial output: $(tail -3 "$TMPD/new.log" | tr '\n' ' ')"; echo "STARTDETAIL: $pass passed, $fail failed"; exit 1; }

# The last `detail row=<n>` line logged after the search `<term>` (empty when there is none).
last_detail() { # last_detail <serial> <term> <row> -> the whole line
    awk -v t="launcher: search [$2]" -v r="launcher: detail row=$3 " \
        'index($0, t) == 1 { on = 1; next } on && index($0, "launcher: search [") == 1 { on = 0 } on && index($0, r) == 1 { line = $0 } END { print line }' "$1"
}
field() { # field <line> <title|kind|actions>
    case "$2" in
        title) sed -n 's/.* title=\[\(.*\)\] kind=\[.*/\1/p' <<< "$1" ;;
        kind) sed -n 's/.* kind=\[\(.*\)\] actions=.*/\1/p' <<< "$1" ;;
        actions) sed -n 's/.* actions=\([0-9]*\).*/\1/p' <<< "$1" ;;
    esac
}

row0=$(last_detail "$S" term 0)
row1=$(last_detail "$S" term 1)
[ -n "$row0" ] && ok "'term': the panel shows row 0 after the search ($(field "$row0" title))" || bad "'term': no panel line for row 0"
[ "$(field "$row0" title)" = "Terminal" ] && ok "'term': row 0 is Terminal" || bad "'term': row 0 is '$(field "$row0" title)'"
[ "$(field "$row0" kind)" = "App" ] && ok "'term': kind of an app row is App" || bad "'term': kind is '$(field "$row0" kind)'"
[ "$(field "$row0" actions)" -ge 4 ] 2>/dev/null && ok "'term': an app offers $(field "$row0" actions) actions (open, location, pin x2, uninstall)" || bad "'term': app actions '$(field "$row0" actions)'"
[ -n "$row1" ] && ok "'term': arrow down moves the panel to row 1 ($(field "$row1" title))" || bad "'term': arrow down did not update the panel"
[ -n "$row1" ] && [ "$(field "$row1" title)" != "$(field "$row0" title)" ] && ok "'term': row 1 shows another title than row 0" || bad "'term': panel title did not change with the selection"

calc=$(last_detail "$S" "2+3" 0)
[ "$(field "$calc" title)" = "= 5" ] && ok "'2+3': the panel shows the result" || bad "'2+3': panel title '$(field "$calc" title)'"
[ "$(field "$calc" kind)" = "Calculator" ] && ok "'2+3': kind Calculator" || bad "'2+3': kind '$(field "$calc" kind)'"

file=$(last_detail "$S" zzqq 0)
[ "$(field "$file" kind)" = "File" ] && ok "'zzqq': a file row has kind File" || bad "'zzqq': kind '$(field "$file" kind)'"
[ "$(field "$file" actions)" = "2" ] && ok "'zzqq': a file offers open + open folder" || bad "'zzqq': file actions '$(field "$file" actions)'"

setting=$(last_detail "$S" settings 0)
[ -n "$setting" ] && ok "'settings': panel line for the top row ($(field "$setting" title) / $(field "$setting" kind))" || bad "'settings': no panel line"

for id in 7 8; do
    grep -aq "launcher: rect id=$id " "$S" && ok "detail panel element id=$id is reported as a rectangle" || bad "no rectangle for detail panel element id=$id"
done
rect_field() { grep -a "launcher: rect id=$1 " "$S" | tail -1 | sed -n "s/.* $2=\\([0-9]*\\).*/\\1/p"; }
list_right=$(( $(rect_field 2 x | sed 's/^$/0/') + $(rect_field 2 w | sed 's/^$/0/') ))
[ "$(rect_field 7 x | sed 's/^$/0/')" -ge "$list_right" ] && ok "the detail card stands right of the result list" || bad "the detail card overlaps the result list"
[ "$(rect_field 8 y | sed 's/^$/0/')" -gt "$(rect_field 7 y | sed 's/^$/99999/')" ] && ok "the action list stands below the header card" || bad "the action list is not below the header card"
[ "$(rect_field 7 h | sed 's/^$/0/')" -ge 100 ] && ok "the header card is large" || bad "the header card is small"
nomatch_block=$(awk 'index($0, "launcher: search [zzzzqqq]") == 1 { on = 1; next } on && index($0, "launcher: search [") == 1 { on = 0 } on' "$S")
grep -aq "launcher: rect id=7 " <<< "$nomatch_block" && bad "no-match search still reports a detail card" || ok "no-match search: no detail card"

for f in 01-term 02-term-down; do [ -s "$TMPD/new/$f.ppm" ] || bad "missing picture $f"; done
if [ -s "$TMPD/new/01-term.ppm" ] && [ -s "$TMPD/new/02-term-down.ppm" ]; then
    # the right side of the window (detail panel) must change when the cursor moves down
    n=$(python3 -I tools/menualive/check.py diff "$TMPD/new/01-term.ppm" "$TMPD/new/02-term-down.ppm" 650 450 950 1030 | sed 's/changed=//')
    [ "${n:-0}" -gt 200 ] && ok "pixels change when the cursor moves (changed=$n)" || bad "picture does not change when the cursor moves (changed=${n:-?})"
fi

# a click on "Pin to Start" (action 2) of the second row reaches the app provider and logs its run
grep -aq 'launcher: detail action row=1 i=2' "$S" && ok "a click on an action row runs it (Pin to Start of row 1)" || bad "the click on the action row did nothing"

echo "== mutant: the main loop never follows the selection =="
[ -s "$M" ] || bad "mutant: no serial output"
mrow1=$(last_detail "$M" term 1)
[ -z "$mrow1" ] && ok "mutant: arrow down does not update the panel (the gate can see the difference)" || bad "mutant: the panel still followed the selection -- the test is blind"

echo
echo "STARTDETAIL: $pass passed, $fail failed"
[ "$fail" = 0 ]
