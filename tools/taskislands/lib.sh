# SPDX-License-Identifier: GPL-2.0-only
# Shared by the gates of this folder (sourced): counters, the striped wallpaper, a mutant tree for counter-proofs.
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }

# stripes <png> <width> <height>: red and blue stripes, 8 px each, so bare wallpaper and blurred glass cannot be confused.
stripes() {
    python3 -I - "$@" <<'PY'
import sys
from PIL import Image
width, height = int(sys.argv[2]), int(sys.argv[3])
img = Image.new("RGB", (width, height))
for x in range(width):
    img.paste((200, 40, 40) if (x // 8) % 2 == 0 else (40, 40, 200), (x, 0, x + 1, height))
img.save(sys.argv[1])
PY
}

# mutant_tree <dir>: a copy of the working tree that a counter-proof may damage.
mutant_tree() {
    mkdir -p "$1"
    git ls-files -co --exclude-standard -z | grep -zv '^docs/shots' | tar --null -c -T - | tar -x -C "$1"
}
