# SPDX-License-Identifier: GPL-2.0-only
# Helpers of tools/snip/run.sh (sourced; expects OUT, B, PROGS).

pass=0
fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
num() { local name=$1 val=$2 op=$3 want=$4
    if [ -z "${val:-}" ]; then bad "$name: no number (want $op $want)"; return; fi
    # cmp_png reports a broken comparison as -1/-2; that must never satisfy an "lt" probe.
    case $val in -*) bad "$name: comparison failed ($val)"; return ;; esac
    if [ "$val" -"$op" "$want" ] 2>/dev/null; then ok "$name: $val"
    else bad "$name: $val, want $op $want"; fi
}
has()   { grep -qaF "$2" "$1" 2>/dev/null && ok "$3" || bad "$3 -- '$2' missing"; }
hasnt() { grep -qaF "$2" "$1" 2>/dev/null && bad "$3 -- '$2' present" || ok "$3"; }

# compare a guest PNG with a window of the host screendump; prints promille equal, or -1/-2
cmp_png() { # png ppm x y w h
python3 -W ignore - "$@" <<'PY'
import sys
from PIL import Image, ImageChops
png, ppm = sys.argv[1], sys.argv[2]
x, y, w, h = map(int, sys.argv[3:7])
try:
    a = Image.open(png); a.verify(); a = Image.open(png).convert("RGB")
    b = Image.open(ppm).convert("RGB").crop((x, y, x + w, y + h))
except Exception:
    print(-1); sys.exit(0)
if a.size != b.size:
    print(-2); sys.exit(0)
d = ImageChops.difference(a, b)
same = sum(1 for p in d.getdata() if p == (0, 0, 0))
print(same * 1000 // (w * h))
PY
}

# pixels of a kind (red = the pen ink, light = window chrome) inside a box of an image; -1 = unreadable
count_px() { # file kind x y w h
python3 -W ignore - "$@" <<'PY'
import sys
from PIL import Image
try:
    x, y, w, h = map(int, sys.argv[3:7])
    im = Image.open(sys.argv[1]).convert("RGB").crop((x, y, x + w, y + h))
except Exception:
    print(-1); sys.exit(0)
test = {"red": lambda p: p[0] > 180 and p[1] < 90 and p[2] < 90,
        "light": lambda p: min(p) > 225}[sys.argv[2]]
print(sum(1 for p in im.getdata() if test(p)))
PY
}

# field x|y|w|h of the first "snip: saved" line
field() { grep -a 'snip: saved' "$1" | head -1 | sed -n "s/.* $2=\([0-9]*\).*/\1/p"; }

image_bit() {
    local t
    t=$(grep -a 'snip: clip typ=' "$1" | head -1 | sed 's/.*typ=//' | tr -dc '0-9')
    if [ -n "$t" ] && [ $(( t & 8 )) -ne 0 ]; then ok "clipboard holds an IMAGE entry (type $t)"
    else bad "clipboard type '$t' has no image bit"; fi
}

# copies <guest path> out of the run directory's disk into <dir>.png
guest_png() { bash tools/mkfsfi/mkfs.sh cat "$1/disk.img" "$2" > "$1.png" 2>/dev/null; }

# run_keys <dir> <monitor command>... : desktop with keyboard, then the commands
run_keys() {
    local dir=$1; shift
    local mons=() c
    for c in "$@"; do mons+=("mon=$c"); done
    bash "$B" "$dir" kbd=yes warten=3 extra="wighalt=75" progs="$PROGS" "${mons[@]}" > "$dir.log" 2>&1
}

# run_cli <dir> <wigapp command line> [extra build.sh args...] : one program, no desktop
run_cli() {
    local dir=$1 app=$2; shift 2
    bash "$B" "$dir" desk=no warten=14 progs="snip sh echo ls cat theme" extra="wigapp=$app" "$@" > "$dir.log" 2>&1
}

# fills DRAG: open the overlay, move to the middle right, drag about 200x120
drag_commands() {
    local i
    DRAG=("sendkey meta_l-shift-s" "warte 14")
    for i in 1 2 3 4 5 6 7 8 9 10 11 12; do DRAG+=("mouse_move -120 -120"); done
    DRAG+=("warte 1")
    for i in 1 2 3; do DRAG+=("mouse_move 100 100"); done
    for i in 1 2 3 4 5 6 7; do DRAG+=("mouse_move 100 0"); done
    DRAG+=("warte 1" "mouse_button 1" "warte 1")
    for i in 1 2 3 4; do DRAG+=("mouse_move 50 30" "warte 0.3"); done
    DRAG+=("mouse_button 0" "warte 14")
}

# fills BAR: open the overlay, click "Window", then "Full screen"
toolbar_commands() {
    local i
    BAR=("sendkey meta_l-shift-s" "warte 14")
    for i in 1 2 3 4 5 6 7 8 9 10 11 12; do BAR+=("mouse_move -120 -120"); done
    BAR+=("warte 1")
    for i in 1 2 3 4 5; do BAR+=("mouse_move 100 0"); done
    BAR+=("mouse_move 0 42" "warte 1" "mouse_button 1" "mouse_button 0" "warte 3")
    BAR+=("mouse_move 140 0" "warte 1" "mouse_button 1" "mouse_button 0" "warte 14")
}

# fills PEN: in the editor, draw one horizontal pen stroke, then Ctrl+S
pen_commands() { # screendump
    local i
    PEN=("warte 8")
    for i in 1 2 3 4 5 6 7 8 9 10 11 12; do PEN+=("mouse_move -120 -120"); done
    PEN+=("warte 1")
    for i in 1 2 3; do PEN+=("mouse_move 100 100"); done
    PEN+=("warte 1" "mouse_button 1" "warte 1")
    for i in 1 2; do PEN+=("mouse_move 100 0" "warte 0.4"); done
    PEN+=("mouse_button 0" "warte 4" "screendump $1" "sendkey ctrl-s" "warte 8")
}

# build_mutant <name> <file below kernel/user> <old> <new>: a snip with one edit, in $OUT/<name>.bin/snip.elf.
# Boot it with run_cli ... progs="$NOSNIP" xfile="$(mutant_xfile <name>)": the image must not hold the real one too.
NOSNIP="sh echo ls cat theme"
mutant_xfile() { echo "/bin/snip=$OUT/$1.bin/snip.elf@0755"; }
build_mutant() {
    local src="$OUT/$1.src" bin="$OUT/$1.bin"
    mkdir -p "$src" "$bin"
    cp -as "$ROOT/kernel/user/"* "$src/"
    rm -f "$src/$2"
    python3 -c 'import sys
source = open(sys.argv[1]).read()
assert sys.argv[3] in source
open(sys.argv[2], "w").write(source.replace(sys.argv[3], sys.argv[4], 1))' \
        "$ROOT/kernel/user/$2" "$src/$2" "$3" "$4" || return 1
    USRC="$src" bash tools/sync/build.sh "$bin" 0 snip > "$OUT/$1.build.log" 2>&1
}
