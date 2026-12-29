#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/ptrcapture/run.sh -- the window that saw the press keeps the pointer until the button is up (wmcapture.fi).
#
# WHAT IT MEASURES (QEMU, window server up, word `hwheeltest`, lines `pc:` from kernel/ui/wm/wmcapturedemo.fi): two
# windows side by side, press in A, everything else elsewhere.
#   1. over B and above-left of A: A hears the moves with real (also negative) positions, B hears nothing;
#   2. release over B: A hears it, B does not; the next plain move belongs to B again;
#   3. the right button behaves the same;
#   4. a client that gives the pointer free (wayd, drag and drop): B hears the rest;
#   5. the holder closes and another window takes its slot: that window hears nothing.
# COUNTER-PROOF: a mutant whose `wmcapture.target` always answers with the window under the pointer must fail 1 to 3.
#
# Usage: [PC_KERNEL=<kernel.mb>] bash tools/ptrcapture/run.sh   (builds its own kernels when unset)
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/qemu.sh >/dev/null 2>&1
. tools/lib/mutant.sh
T=$(mktemp -d)
trap 'git worktree remove --force "$T/old" >/dev/null 2>&1; rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
row() { grep -a "^pc: $1 " "$T/$2.txt" | head -1 | tr -d '\r' | sed "s/^pc: $1 *//"; }
want() { # <tag> <step> <expected row> <meaning>
    local got; got=$(row "$2" "$1")
    [ "$got" = "$3" ] && ok "$4" || bad "$4: got '$got', expected '$3'"
}

build() { # <tree> <out>
    (cd "$1" && bash tools/build-kernel.sh "$2" >"$T/build.log" 2>&1) || { echo "build failed"; tail -20 "$T/build.log"; exit 1; }
}
run_case() { # <tag> <kernel>
    timeout 120 $QEMU_X86 -kernel "$2" -m 256 -append "gfx disp wm wmhold osum vfs hwheeltest nokbd" \
        -serial "file:$T/$1.txt" -display none -no-reboot -vga std \
        -drive "file=$T/d.img,format=raw,if=ide,index=0" \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 >/dev/null 2>&1
    grep -a '^pc: ' "$T/$1.txt" | tr -d '\r' | sed 's/^/   /'
}

K=${PC_KERNEL:-$T/new.mb}
[ -z "${PC_KERNEL:-}" ] && build . "$K"
bash tools/mkfsfi/mkfs.sh build "$T/d.img" 32768 --v3 /lib/ \
    /lib/mono.ttf=assets/osum-mono.ttf /lib/sans.ttf=assets/osum-sans.ttf >/dev/null 2>&1

DOWN=2; UP=3; MOVE=4
echo "== new kernel"
run_case new "$K"
want new down      "a $DOWN:100,100 b -"   "press in A"
want new over-b    "a $MOVE:410,50 b -"    "held over B: A hears the move, B nothing"
want new above-left "a $MOVE:-20,-60 b -"   "held above and left of A: negative position"
want new up-b      "a $UP:410,60 b -"      "release over B goes to A"
want new after     "a - b $MOVE:60,60"     "after the release the pointer belongs to B"
want new r-up-b    "a $UP:410,50 b -"      "right button: release over B goes to A"
want new free-b    "a - b $MOVE:50,50"     "given free: B hears the held pointer"
want new free-up-b "a - b $UP:50,60"       "given free: B hears the release"
want new gone-b    "a - b $MOVE:50,50"     "holder closed: the window in its slot holds nothing"

if [ -z "${PC_KERNEL:-}" ]; then
    echo "== counter-proof: mutant without the capture"
    mutant_tree "$T/old" kernel/ui/wm/wmcapture.fi target 'return under' || { echo "mutant tree failed"; exit 1; }
    build "$T/old" "$T/old.mb"
    run_case old "$T/old.mb"
    [ "$(row over-b old)" = "a - b $MOVE:50,50" ] && ok "mutant: B hears the move of a press in A" || bad "counter-proof: over-b '$(row over-b old)'"
    [ "$(row up-b old)" = "a - b $UP:50,60" ] && ok "mutant: A never hears its release" || bad "counter-proof: up-b '$(row up-b old)'"
fi

echo "ptrcapture: $pass ok, $fail fail"
[ "$fail" -eq 0 ]
