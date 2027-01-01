#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/viewerui/run.sh [shot folder] -- the viewer window in QEMU: empty start, a damaged file, then
# previous/next through music, video, PDF and picture in the same window (tools/viewerui/walk.txt).
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
. tools/lib/firnenv.sh
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
OUT=${1:-$T/shots}
mkdir -p "$OUT" "$T/data"
pass=0
fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }

python3 -c 'import PIL, reportlab' 2>/dev/null && command -v ffmpeg >/dev/null \
    || { echo "VIEWERUI: skipped, needs Pillow, reportlab and ffmpeg"; exit 0; }
python3 - "$T/data" <<'PY'
import sys
from PIL import Image, ImageDraw
from reportlab.pdfgen import canvas
d = sys.argv[1]
im = Image.new("RGB", (640, 420), (40, 90, 160))
g = ImageDraw.Draw(im)
g.ellipse((200, 80, 440, 320), fill=(240, 190, 60))
g.rectangle((0, 330, 640, 420), fill=(40, 140, 80))
im.save(d + "/a-photo.png")
c = canvas.Canvas(d + "/b-paper.pdf")
for page in (1, 2):
    c.setFont("Helvetica", 28)
    c.drawString(72, 760, "Viewer test page %d" % page)
    c.rect(72, 500, 300, 160, fill=1)
    c.showPage()
c.save()
open(d + "/e-broken.png", "wb").write(b"\x89PNG\r\n\x1a\n" + b"not a picture" * 20)
PY
ffmpeg -y -v error -f lavfi -i testsrc2=size=320x240:rate=15 -f lavfi -i sine=frequency=440 \
    -c:v libx264 -profile:v baseline -pix_fmt yuv420p -c:a aac -t 30 "$T/data/c-film.mp4"
ffmpeg -y -v error -f lavfi -i sine=frequency=330 -c:a libmp3lame -t 30 "$T/data/d-song.mp3"

FILES=()
for f in "$T/data"/*; do FILES+=("xfile=/data/${f##*/}=$f" "xfile=/users/tester/${f##*/}=$f"); done
for f in bold:osum-sans-bold serif:osum-serif serifb:osum-serif-bold; do
    FILES+=("xfile=/lib/${f%%:*}.ttf=$ROOT/assets/${f##*:}.ttf")
done
PROGS="desktop taskbar settings launcher explorer netview taskmgr edit sh echo ls cat ps uname date df mkdir rm cp mv grep head tail wc find du chmod id whoami touch true false sleep kill sort uniq rmdir theme locate dhcp host ping netstat notify orientbus act mediad viewer"
export DESIGNBUILD="$T/build"
bash tools/design/eh6.sh "$T/o" res=1280x800 accel=kvm ton=ja usb=nein mode=light progs="$PROGS" lang=en tafel=nein uiscale=1 \
    "${FILES[@]}" drehbuch=tools/viewerui/walk.txt > "$T/o.log" 2>&1 < /dev/null
cp "$T/o"/*.ppm "$T/o/serial.txt" "$T/o/fahren.log" "$T/o.log" "$OUT/" 2>/dev/null

S="$T/o/serial.txt"
seen() { grep -qaE "$1" "$S" 2>/dev/null && ok "$2" || bad "$2"; }
seen 'viewer: ready' "empty start"
seen 'viewer: refused [0-9]+ e-broken.png' "damaged picture refused with a message"
seen 'viewer: open kind=4 d-song.mp3' "music in the same window"
seen 'viewer: open kind=3 c-film.mp4' "video in the same window"
seen 'viewer: open kind=2 b-paper.pdf' "PDF in the same window"
seen 'viewer: image a-photo.png +png +640 × 420' "picture with its details"
grep -qaE 'panic|user fault' "$S" 2>/dev/null && bad "crash in the log" || ok "no crash"
echo
echo "VIEWERUI: $pass passed, $fail failed"
[ "$fail" = 0 ]
