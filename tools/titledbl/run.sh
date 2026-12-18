#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/titledbl/run.sh -- a double click on a title bar maximises on the second RELEASE, never while the button is held.
#
# WHAT IT MEASURES (QEMU, window server up, word `hwheeltest`, lines `td:` from kernel/ui/wm/wmtitledemo.fi):
#   1. one click: not maximised;
#   2. click, then second press held: still not maximised (this is what a touchpad tap-and-hold looks like);
#   3. the second release without movement: maximised;
#   4. second press held and dragged: the window moves (x changes), it is not maximised;
#   5. second press dragged and brought back to the grab point: still a drag, not maximised.
# COUNTER-PROOF: the same series on a kernel whose wminput.fi is the version from before the fix (OLD_BASE) must show
# the maximise at the second press and after the drag, or the gate measured nothing.
#
# Usage: [TD_KERNEL=<kernel.mb>] bash tools/titledbl/run.sh   (builds its own kernels when unset)
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/qemu.sh >/dev/null 2>&1
OLD_BASE=42045f4b9   # last main commit whose title_double() maximised on the second press
T=$(mktemp -d)
trap 'git worktree remove --force "$T/old" >/dev/null 2>&1; rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
has() { grep -aq "$1" "$T/$2.txt"; }

build() { # <tree> <out>
    (cd "$1" && bash tools/build-kernel.sh "$2" >"$T/build.log" 2>&1) || { echo "build failed"; tail -20 "$T/build.log"; exit 1; }
}
run_case() { # <tag> <kernel>
    timeout 120 $QEMU_X86 -kernel "$2" -m 256 -append "gfx disp wm wmhold osum vfs hwheeltest nokbd" \
        -serial "file:$T/$1.txt" -display none -no-reboot -vga std \
        -drive "file=$T/d.img,format=raw,if=ide,index=0" \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 >/dev/null 2>&1
}

K=${TD_KERNEL:-$T/new.mb}
[ -z "${TD_KERNEL:-}" ] && build . "$K"
git worktree add --detach "$T/old" HEAD >/dev/null 2>&1 || { echo "worktree failed"; exit 1; }
git show "$OLD_BASE:kernel/ui/wm/wminput.fi" > "$T/old/kernel/ui/wm/wminput.fi" || { echo "no $OLD_BASE"; exit 1; }
# The old file predates the resize zone module (wmgrip): point it at the current edge API.
sed -i -e 's/wmcursor\.SZ_/wmgripgeom.SZ_/g' \
    -e 's/wmcursor\.grip_mask(state, i, local_x, local_y)/wmgrip.mask(state, i, x, y)/' \
    -e 's/^import ui.wm.wmgrab$/import ui.wm.wmgrab\nimport ui.wm.wmgrip\nimport ui.wm.wmgripgeom/' "$T/old/kernel/ui/wm/wminput.fi"
build "$T/old" "$T/old.mb"
bash tools/mkfsfi/mkfs.sh build "$T/d.img" 32768 --v3 /lib/ \
    /lib/mono.ttf=assets/osum-mono.ttf /lib/sans.ttf=assets/osum-sans.ttf >/dev/null 2>&1

echo "== new kernel"
run_case new "$K"
grep -a '^td: ' "$T/new.txt" | sed 's/^/   /'
has '^td: single max=0 ' new && ok "one click does not maximise" || bad "single click"
has '^td: dbl-press2 max=0 ' new && ok "second press held (tap-and-hold): not maximised" || bad "second press"
has '^td: dbl-click max=1 ' new && ok "second release without movement maximises" || bad "double click"
has '^td: dbl-drag max=0 x=1[6-9][0-9]\r\?$' new && ok "second press dragged: window moved, not maximised" || bad "drag"
has '^td: drag-ret max=0 ' new && ok "dragged and returned: still no maximise" || bad "drag and return"

echo "== counter-proof: wminput.fi from $OLD_BASE"
run_case old "$T/old.mb"
grep -a '^td: ' "$T/old.txt" | sed 's/^/   /'
has '^td: dbl-press2 max=1 ' old && ok "old code maximises at the second press" || bad "counter-proof: old code did not maximise at the press"

echo "titledbl: $pass ok, $fail fail"
[ "$fail" -eq 0 ]
