#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/wallpaper/run.sh -- gate: every wallpaper that ships is at least half as wide as the biggest screen and sharp, and
# the one loader (uikit/wpimage) really delivers that sharpness on a booted desktop.
#
#   heavy bash tools/wallpaper/run.sh        (4 QEMU boots, about 12 minutes)
#
# Parts: (1) static file check + its counter-proofs, (2) host test of the area filter + a mutant that samples instead of
# averaging, (3) booted desktops: the default wallpaper, the old 480 px baseline (must look blurrier), a 4K dot grid (the
# shrink must average) and a recipe.
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
export FIRNLIB="$ROOT/lib"
. tools/lib/summary.sh
summary_begin WALLPAPER
. tools/lib/firnenv.sh
D=$(mktemp -d)
trap 'rm -rf "$D"; summary_guard' EXIT
pass=0
fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }

# the booted default desktop must be at least this much sharper than the old 480 px picture shown on the same screen
SHARPER_RATIO=1.5

echo "== static: shipped wallpaper files =="
python3 -I tools/wallpaper/check.py "$ROOT" > "$D/check.log" 2>&1 && ok "shipped wallpapers pass" || { bad "shipped wallpapers"; cat "$D/check.log"; }
grep -E "^(OK|FAIL)" "$D/check.log" | sed 's/^/        /'

echo "== static counter-proofs =="
fake_root() { # fake_root <name>: a tree with only what check.py reads
    local r="$D/$1"
    mkdir -p "$r/assets" "$r/kernel/user/uikit" "$r/tools/wallpaper"
    cp kernel/user/uikit/wpimage.fi "$r/kernel/user/uikit/"
    : > "$r/tools/wallpaper/lowres.tsv"
    echo "$r"
}
python3 -I - "$D" <<'PY'
import sys
import numpy as np
from PIL import Image
d = sys.argv[1]
rng = np.random.default_rng(7)
noise = Image.fromarray(rng.integers(0, 255, (270, 480, 3), dtype=np.uint8), "RGB")
wide = Image.fromarray(rng.integers(0, 255, (1400, 2600, 3), dtype=np.uint8), "RGB")
noise.save(d + "/small.jpg", quality=90)
wide.save(d + "/progressive.jpg", quality=90, progressive=True)
data = open(d + "/progressive.jpg", "rb").read()
open(d + "/lossless.jpg", "wb").write(data.replace(b"\xff\xc2\x00\x11", b"\xff\xc3\x00\x11", 1))
PY
r=$(fake_root small); cp "$D/small.jpg" "$r/assets/wallpaper-x.jpg"
python3 -I tools/wallpaper/check.py "$r" > "$D/small.log" 2>&1 && bad "a 480 px wallpaper was accepted" || ok "a 480 px wallpaper is refused"
r=$(fake_root prog); cp "$D/progressive.jpg" "$r/assets/wallpaper-x.jpg"
python3 -I tools/wallpaper/check.py "$r" > "$D/prog.log" 2>&1 && ok "a progressive JPEG is accepted" || bad "a progressive JPEG was refused"
r=$(fake_root lossless); cp "$D/lossless.jpg" "$r/assets/wallpaper-x.jpg"
python3 -I tools/wallpaper/check.py "$r" > "$D/lossless.log" 2>&1 && bad "a lossless JPEG was accepted" || ok "a lossless JPEG is refused"
r=$(fake_root flat); python3 -I -c "
from PIL import Image
Image.new('RGB', (2600, 1400), (90, 120, 160)).save('$r/assets/wallpaper-x.png')"
python3 -I tools/wallpaper/check.py "$r" > "$D/flat.log" 2>&1 && bad "a flat picture was accepted" || ok "a flat (blurred-out) picture is refused"
r=$(fake_root stale); cp assets/wallpaper-sea.jpg "$r/assets/"; printf 'assets/wallpaper-sea.jpg\t100\tstale\n' > "$r/tools/wallpaper/lowres.tsv"
python3 -I tools/wallpaper/check.py "$r" > "$D/stale.log" 2>&1 && ok "a lowres.tsv line on a small file is accepted" || bad "a recorded low-res file is refused"
r=$(fake_root big); python3 -I -c "
from PIL import Image
im = Image.open('assets/wallpaper-sea.jpg').resize((2600, 1463)); im.save('$r/assets/wallpaper-sea.jpg', quality=90)"
printf 'assets/wallpaper-sea.jpg\t100\tstale\n' > "$r/tools/wallpaper/lowres.tsv"
python3 -I tools/wallpaper/check.py "$r" > "$D/big.log" 2>&1 && bad "a stale lowres.tsv line was accepted" || ok "a stale lowres.tsv line is refused"

echo "== host: area filter =="
build_shrink() { # build_shrink <uikit dir> <out>
    mkdir -p "$2.d"
    ln -s "$1" "$2.d/uikit"
    cp tests/wpshrink/shrink.fi "$2.d/"
    "$FIRNC" --profile=app "$2.d/shrink.fi" -o "$2" > "$2.log" 2>&1
}
build_shrink "$ROOT/kernel/user/uikit" "$D/shrink" && "$D/shrink" > "$D/shrink.out" 2>&1 && ok "wpshrink host test" || { bad "wpshrink host test"; head -8 "$D/shrink.log" "$D/shrink.out"; }
# mutant: every destination pixel copies one source pixel (sampling): the chequer test must go red
mkdir "$D/mutuikit"
for f in kernel/user/uikit/*.fi; do ln -s "$ROOT/$f" "$D/mutuikit/$(basename "$f")"; done
rm "$D/mutuikit/wpshrink.fi"
sed -e 's|let y1: u64 = span_end(dy, y0, sh, dh)|let y1: u64 = y0 + 1|' -e 's|let x1: u64 = span_end(dx, x0, sw, dw)|let x1: u64 = x0 + 1|' kernel/user/uikit/wpshrink.fi > "$D/mutuikit/wpshrink.fi"
cmp -s "$D/mutuikit/wpshrink.fi" kernel/user/uikit/wpshrink.fi && bad "mutant is identical to the original"
build_shrink "$D/mutuikit" "$D/shrinkmut" && "$D/shrinkmut" > "$D/shrinkmut.out" 2>&1 && bad "sampling filter passes the host test" || ok "a sampling filter turns the host test red"

echo "== device: booted desktops (1280x800) =="
python3 -I tools/wallpaper/mkcases.py "$ROOT" "$D"
boot_case() { # boot_case <name> <wallpaper file>
    bash tools/alltag/build.sh "$D/b-$1" res=1280x800 uitrace=yes warten=10 shot=yes "xfile=/etc/wallpaper=$2" > "$D/b-$1.log" 2>&1
    [ -s "$D/b-$1/desktop.ppm" ] && [ -s "$D/b-$1/serial.txt" ] || { bad "$1: no desktop picture (build or boot failed)"; tail -3 "$D/b-$1.log"; return 1; }
    python3 -I tools/wallpaper/devcheck.py "$1" "$D/b-$1/serial.txt" "$D/b-$1/desktop.ppm" "$ROOT" > "$D/$1.chk" 2>&1 && ok "$1: judged" || bad "$1: judged"
    sed 's/^/        /' "$D/$1.chk"
}
boot_case shipped assets/wallpapers/lake.jpg
boot_case old480 "$D/old480.osym"
boot_case dots "$D/dots4k.png"
boot_case recipe assets/wallpapers/aurora.wall

lap() { sed -n "s/^$1: image=[^ ]* lapvar=\([0-9.]*\).*/\1/p" "$D/$1.chk" | head -1; }
new=$(lap shipped); old=$(lap old480)
if [ -n "$new" ] && [ -n "$old" ] && awk -v s="$new" -v o="$old" -v r="$SHARPER_RATIO" 'BEGIN { exit !(s > o * r) }'; then
    ok "sharpness before/after: old 480 px lapvar $old -> default wallpaper $new (at least x$SHARPER_RATIO)"
else
    bad "the default wallpaper (lapvar ${new:-?}) is not x$SHARPER_RATIO sharper than the 480 px baseline (${old:-?})"
fi

summary_emit "$pass" "$fail" 14
