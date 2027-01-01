#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/taskislands/fullscreen.sh -- a fullscreen window covers both islands of the floating task bar.
#
#   /root/jarvis/bin/heavy bash tools/taskislands/fullscreen.sh
#
# Machine 1: the terminal, made fullscreen with F11 (the window server's own key). Islands covered, a click where
# the clock was reaches the window and opens nothing, the Windows key opens the start menu above it and esc closes
# it again, leaving fullscreen brings the islands back and the clock opens its calendar.
# Machine 2: the video player, fullscreen by its own key (WS_FULLSCREEN), playing a plain green clip.
# COUNTER-PROOF: a kernel that keeps fullscreen windows on the normal layer leaves the islands on top and must fail.
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
TMPD=$(mktemp -d)
trap 'rm -rf "$TMPD"' EXIT
. tools/taskislands/lib.sh
PROGS="desktop taskbar settings launcher explorer term sh echo ls cat ps uname date df mkdir rm cp mv grep head tail wc find du chmod id whoami touch true false sleep kill sort uniq"
MEDIA_PROGS="$PROGS viewer mediad act orientbus notify"
command -v ffmpeg >/dev/null || { echo "FULLSCREEN: skipped, ffmpeg is missing"; exit 0; }
stripes "$TMPD/stripes.png" 1280 800
ffmpeg -y -v error -f lavfi -i "color=c=0x10a040:size=320x200:rate=10" -c:v libx264 -profile:v baseline \
    -pix_fmt yuv420p -g 10 -t 600 "$TMPD/green.mp4" || { echo "FAILED: no test clip"; exit 1; }

# 1197,745 is the clock in the status island (see run.sh).
cat > "$TMPD/f11.txt" <<'DREH'
warteauf 'taskbar: island 1' || 180
warte 8
fahre 640,300
warte 1
foto before
taste f11
warte 6
foto full
klick 1197,745
warte 5
fahre 640,300
warte 1
foto clicked
taste meta_l
warte 6
foto menu
taste esc
warte 5
foto closed
tippe zzzz
warte 4
foto typed
taste f11
warte 6
foto back
klick 1197,745
warte 6
foto calendar
DREH

cat > "$TMPD/video.txt" <<'DREH'
warteauf 'taskbar: island 1' || 180
warte 8
taste meta_l
warte 6
tippe video
taste ret
warteauf 'viewer: ready' || 120
warte 4
marke explorer: ready
taste o
warteneu explorer: ready || 90
warte 6
taste end
warte 1
taste ret
warteauf 'vplay: state playing' || 90
warte 3
taste f
warteauf 'vplay: view full' || 30
warteauf 'vplay: bar off' || 30
warte 3
foto full
taste esc
warteauf 'vplay: view normal' || 30
warte 4
foto back
DREH

f11_boot() { # <tree> <name>
    (cd "$1" && DESIGNBUILD="$TMPD/build-$2" bash tools/design/eh6.sh "$TMPD/$2" res=1280x800 accel=kvm mode=dark tafel=nein \
        pins=terminal,explorer progs="$PROGS" tbextra="align=center" xfile="/etc/wallpaper=$TMPD/stripes.png" \
        extra="nostart wigapp=/bin/term" drehbuch="$TMPD/f11.txt") > "$TMPD/$2.log" 2>&1
}
video_boot() {
    DESIGNBUILD="$TMPD/build-video" bash tools/design/eh6.sh "$TMPD/video" res=1280x800 accel=kvm ton=ja usb=nein mode=dark \
        tafel=nein lang=en progs="$MEDIA_PROGS" tbextra="align=center" xfile="/etc/wallpaper=$TMPD/stripes.png" \
        xfile="/data/zz.mov=$TMPD/green.mp4" xfile="/users/tester/zz.mov=$TMPD/green.mp4" \
        drehbuch="$TMPD/video.txt" > "$TMPD/video.log" 2>&1 < /dev/null
}
judge() { # <mode> <name>
    [ -s "$TMPD/$2/full.ppm" ] && [ -s "$TMPD/$2/serial.txt" ] || return 2
    python3 -I tools/taskislands/fullscreen.py "$1" "$TMPD/$2"
}
claims() { # <mode> <name> <label>
    judge "$1" "$2"
    case $? in
        0) ok "$3" ;;
        1) bad "$3 (see lines above)" ;;
        *) bad "$3: no picture"; tail -n 15 "$TMPD/$2.log" ;;
    esac
}

f11_boot "$ROOT" real
claims f11 real "F11 window over both islands"
video_boot
claims video video "fullscreen video player over both islands"

mutant_tree "$TMPD/mutant"
sed -i 's/wmcore.set_layer(state, i, wmlayout.L_FULL)/wmcore.set_layer(state, i, wmlayout.L_NORMAL)/' \
    "$TMPD/mutant/kernel/ui/wm/wmworkarea.fi"
f11_boot "$TMPD/mutant" mutant
judge f11 mutant > "$TMPD/mutant.judge"
case $? in
    1) ok "COUNTER-PROOF: without the fullscreen layer the gate fails" ;;
    0) bad "COUNTER-PROOF: without the fullscreen layer the gate still passes"; cat "$TMPD/mutant.judge" ;;
    *) bad "COUNTER-PROOF: the mutant gave no picture"; tail -n 5 "$TMPD/mutant.log" ;;
esac
[ -n "${KEEP:-}" ] && { mkdir -p "$KEEP"; cp -r "$TMPD/real" "$TMPD/video" "$KEEP/"; }
echo; echo "FULLSCREEN: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
