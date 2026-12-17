#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Corner ring gate: window frame rim, notification card focus ring and card hover follow ONE arc (see README.md).
#   bash tools/cornerring/run.sh [<keep-dir>]
# Two VM runs (each a `heavy` job): the real tree and a mutant tree that carries the old corner code.
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
KEEP=${1:-}
TMPD=$(mktemp -d)
MUTANT="$TMPD/mutant"
trap 'cd "$ROOT"; git worktree remove --force "$MUTANT" > /dev/null 2>&1; rm -rf "$TMPD"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
PROGS="desktop taskbar settings launcher explorer netview taskmgr edit sh echo ls cat ps uname date df mkdir rm cp mv grep head tail wc find du chmod id whoami touch true false sleep kill sort uniq rmdir theme locate dhcp host ping netstat notify"
TBEXTRA="height=48;align=center;labels=never;clock_seconds=0;clock_date=1;clock_weekday=0;clock_lines=2;clock_year4=1;tray_language=1;tray_chevron=1;tray_group=1"

run_case() { # <name> <tree>
    ( cd "$2" && DESIGNBUILD="$TMPD/$1.build" /root/jarvis/bin/heavy bash tools/design/eh6.sh "$TMPD/$1" \
        res=1280x800 accel=kvm ton=ja mode=dark accent=d64045 progs="$PROGS" moreprogs=term tafel=nein \
        tbextra="$TBEXTRA" drehbuch="$ROOT/tools/cornerring/scene.txt" > "$TMPD/$1.log" 2>&1 < /dev/null )
    [ -n "$KEEP" ] && { mkdir -p "$KEEP/$1"; cp "$TMPD/$1"/*.ppm "$KEEP/$1/" 2>/dev/null; }
}

make_mutant() { # old window cut (outer arc, shifted by the border) and a card node without the panel shape
    git worktree add --detach "$MUTANT" HEAD > /dev/null 2>&1 || { bad "cannot create the mutant tree"; exit 1; }
    sed -i -e 's/let ri: u64 = inner_radius(rad, bo)/let ri: u64 = rad/' \
        -e 's/if ri > 0 \&\& dyb >= bo \&\& dyb - bo < ri as i64 {/if ri > 0 \&\& dyb >= 0 \&\& dyb < ri as i64 {/' \
        -e 's/dyi = (dyb - bo) as u64/dyi = dyb as u64/' "$MUTANT/kernel/ui/wm/wmchrome.fi"
    sed -i 's/fuiscene.canvas2_panel(list/fuiscene.canvas2(list/' "$MUTANT/kernel/user/calpop.fi"
    cmp -s "$ROOT/kernel/ui/wm/wmchrome.fi" "$MUTANT/kernel/ui/wm/wmchrome.fi" && { bad "mutant edit changed nothing (wmchrome)"; exit 1; }
    cmp -s "$ROOT/kernel/user/calpop.fi" "$MUTANT/kernel/user/calpop.fi" && { bad "mutant edit changed nothing (calpop)"; exit 1; }
}
make_mutant

run_case real "$ROOT" &
run_case mutant "$MUTANT" &
wait

if python3 -I tools/cornerring/check.py "$TMPD/real" > "$TMPD/real.check" 2>&1; then
    ok "real tree: window rim, card focus ring and card hover follow one arc"
else
    bad "real tree"; sed 's/^/        /' "$TMPD/real.check"
fi
if python3 -I tools/cornerring/check.py "$TMPD/mutant" > "$TMPD/mutant.check" 2>&1; then
    bad "counter-proof: the old corner code passed the check"
else
    ok "counter-proof: old corner code is red ($(grep -c '^FAIL' "$TMPD/mutant.check") claims)"
fi
python3 -I tools/cornerring/check.py --selftest || fail=$((fail+1))
echo "CORNERRING: $pass passed, $fail failed"
[ "$fail" = 0 ]
