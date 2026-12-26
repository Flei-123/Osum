#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/titledbl/run.sh -- a double click on a title bar maximises on the second RELEASE, never while the button is held.
#
# WHAT IT MEASURES (QEMU, window server up, word `hwheeltest`, lines `td:` from kernel/ui/wm/wmtitledemo.fi):
#   1. one click: not maximised;
#   2. click, then second press held: still not maximised (this is what a touchpad tap-and-hold looks like);
#   3. the second release without movement: maximised;
#   4. second press held and dragged: the window moves (x changes), it is not maximised;
#   5. second press dragged and brought back to the grab point: still a drag, not maximised;
#   6. second press dragged slowly, every step below the drag threshold: still a drag, not maximised;
#   7. a drag followed by one click: that click is not the second half of a double click.
# COUNTER-PROOF: the same series on a mutant kernel whose title_double() maximises on the second press must show
# `max=1` at that press, or the gate measured nothing.
#
# Usage: [TD_KERNEL=<kernel.mb>] bash tools/titledbl/run.sh   (builds its own kernels when unset)
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/qemu.sh >/dev/null 2>&1
. tools/lib/mutant.sh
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
# The pre-fix behaviour: the second press inside the double-click window maximises at once.
PRESS_MAXIMISES='if wmlayout.gs(state, wmlayout.S_STRIPWIN) == i + 1 && time.mono_ns(state) - wmlayout.gs(state, wmlayout.S_STRIPT) < 1000000000 {
        wmchrome.cap_act(state, i, wmlayout.CAP_MAX)
        return
    }'
mutant_tree "$T/old" kernel/ui/wm/wminput.fi title_double "$PRESS_MAXIMISES" || { echo "mutant tree failed"; exit 1; }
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
has '^td: dbl-slow max=0 x=1[5-6][0-9]\r\?$' new && ok "slow drag (steps below the threshold): window moved, not maximised" || bad "slow drag"
has '^td: drag-click max=0 ' new && ok "click right after a drag: not maximised" || bad "click after drag"

echo "== counter-proof: mutant that maximises on the second press"
run_case old "$T/old.mb"
grep -a '^td: ' "$T/old.txt" | sed 's/^/   /'
has '^td: dbl-press2 max=1 ' old && ok "mutant maximises at the second press" || bad "counter-proof: mutant did not maximise at the press"

echo "titledbl: $pass ok, $fail fail"
[ "$fail" -eq 0 ]
