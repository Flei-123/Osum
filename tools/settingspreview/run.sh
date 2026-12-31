#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/settingspreview/run.sh -- pictures of the REAL Settings app (kernel/user/settings.fi) without booting QEMU.
#
#   bash tools/settingspreview/run.sh <page>... | all  [mode=light|dark] [res=1280x800] [scale=1|1.25|1.5|2] [radius=N]
#                                                      [lang=en|de] [text=grey|lcd] [fake=<list>|all] [scheme=<name>] [out=<dir>] [settle=<ms>]
#                                                      [pointer="<x>,<y>,<buttons> ..."]
#
# Page numbers: kernel/user/settings.d/settings.pagemap. One PNG per page: <out>/page-<N>.png (+ page-<N>.log).
# The program is the same settings.elf the image ships; osumrun (src/) runs it on the Linux host and answers its
# system calls (window server, clock, devices) -- see README.md. Seconds for all pages, no heavy slot needed.
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
HERE=tools/settingspreview

pages=() mode=light res=1280x800 scale=1 lang=en text=grey fake="" radius="" scheme="" out="" settle=400 pointer=""
for a in "$@"; do
    case "$a" in
        mode=*|res=*|scale=*|lang=*|text=*|fake=*|radius=*|scheme=*|out=*|settle=*|pointer=*) printf -v "${a%%=*}" '%s' "${a#*=}" ;;
        all) pages=($(awk '/^page /{print $2}' kernel/user/settings.d/settings.pagemap | sort -n | uniq)) ;;
        ''|*[!0-9]*) echo "settingspreview: unknown argument '$a'" >&2; exit 2 ;;
        *) pages+=("$a") ;;
    esac
done
[ "${#pages[@]}" -gt 0 ] || { sed -n '3,10p' "$0" >&2; exit 2; }
# fake= names: nonet (alone: no network stack) tpoldconf wififail moldconf mfalseconf (alone: legacy touchpad.conf, failed Wi-Fi join, mouse.conf with accel=0 / accel=false) wifi wifisaved net touchpad touchscreen mouse sleep battery lid profile backlight gfx multihead audio mic usbnet bt (all = every one)
[ "$fake" = all ] && fake=wifi,net,touchpad,touchscreen,mouse,sleep,battery,lid,profile,backlight,gfx,multihead,audio,mic,usbnet,bt
case "$mode" in light|dark) ;; *) echo "settingspreview: mode must be light|dark" >&2; exit 2 ;; esac
[[ $res =~ ^[0-9]+x[0-9]+$ ]] || { echo "settingspreview: res must look like 1280x800" >&2; exit 2; }
case "$scale" in 1) pct=100 ;; 1.25) pct=125 ;; 1.5) pct=150 ;; 2) pct=200 ;; *) echo "settingspreview: scale must be 1|1.25|1.5|2" >&2; exit 2 ;; esac
[ -n "$out" ] || out="$ROOT/settingspreview-out"
mkdir -p "$out"
out=$(cd "$out" && pwd)

CACHE=${SETTINGSPREVIEW_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/settingspreview/$(printf '%s' "$ROOT" | md5sum | cut -c1-12)}
mkdir -p "$CACHE"
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT

# 1. the host runner (gcc, ~1 s) and the program (firnc through the shared object cache, seconds)
(
    flock 9
    if [ ! -x "$CACHE/osumrun" ] || [ -n "$(find "$HERE/src" -newer "$CACHE/osumrun" -print -quit)" ]; then
        gcc -O2 -Wall -static-pie -fPIE -o "$CACHE/osumrun" "$HERE"/src/*.c || exit 1
    fi
    bash tools/sync/build.sh "$CACHE/build" 0 settings > "$CACHE/build.log" 2>&1 || { cat "$CACHE/build.log" >&2; exit 1; }
    # A copy of its own: the next preview may rebuild the shared program while this one still draws its pages.
    cp "$CACHE/build/settings.elf" "$W/settings.elf" || exit 1
) 9> "$CACHE/lock" || exit 1

# 2. the file tree the app sees; every page gets its own copy (the app writes state files)
bash "$HERE/fixture.sh" "$W/base" mode="$mode" lang="$lang" text="$text" fake="$fake" ${scheme:+scheme="$scheme"} ${radius:+radius="$radius"} || exit 1
mkdir -p "$W/out"

# Screen size the guest reports; the window is the app's own 1000x700 unless the screen is smaller.
RESW=${res%x*}; RESH=${res#*x}
render_page() {
    local p=$1 d="$W/fx-$1"
    cp -a "$W/base" "$d"
    OSUMRUN_W=$RESW OSUMRUN_H=$RESH OSUMRUN_SCALE_PCT=$pct OSUMRUN_SETTLE_MS=$settle OSUMRUN_OUTDIR="$W/out" \
        OSUMRUN_OUT="page-$p.ppm" timeout 60 "$CACHE/osumrun" "$d" "$W/settings.elf" settings "page=$p" \
        > "$W/out/page-$p.log" 2>&1
    echo $? > "$W/out/page-$p.rc"
    rm -rf "$d"
}
export -f render_page
has_fake() { case ",$fake," in *",$1,"*) return 0 ;; esac; return 1; }
{ has_fake wifi || has_fake net; } && export OSUMRUN_FAKE_NET=1
export OSUMRUN_FAKE_HW="$fake" OSUMRUN_POINTER="$pointer"
export W CACHE RESW RESH pct settle

t0=$EPOCHREALTIME
printf '%s\n' "${pages[@]}" | xargs -P "${SETTINGSPREVIEW_JOBS:-$(nproc)}" -I{} bash -c 'render_page {}'
t1=$EPOCHREALTIME

# 3. PPM -> PNG
python3 -I "$HERE/topng.py" "$W/out" "$out" "${pages[@]}"
rc=$?
printf 'settingspreview: %d page(s) in %.1f s -> %s\n' "${#pages[@]}" "$(echo "$t1 - $t0" | bc)" "$out"
exit $rc
