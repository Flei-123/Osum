#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/panelpreview/run.sh -- pictures of the quick settings panel (kernel/user/qs.fi) without booting QEMU.
#
#   bash tools/panelpreview/run.sh [mode=light|dark] [lang=en|de] [scale=1|1.5|2] [fake=<list>] [out=<dir>] [nets=<n>[e]] [page[:key]...]
#
# nets: that many made-up networks (kernel/user/qsnetfake.fi). key: a control pressed on the page, 60 = first network (qsnbase.K_NET0).
# Pages: qpbase.PAGE_* (0 main, 1 Wi-Fi, 2 Bluetooth, 3 sound, 4 shut down, 5 energy modes). One PNG per page: <out>/panel-<N>.png
# (+ .log with the `qs:` report lines). Program: kernel/user/paneldemo.fi, run by osumrun of tools/settingspreview.
set -uo pipefail
cd "$(dirname "$0")/../.."
PREVIEW=tools/settingspreview

pages=() mode=dark lang=en scale=1 fake=wifi,battery,profile,backlight,audio,mic,bt nets="" out="" # the hardware names: settingspreview/run.sh
for a in "$@"; do
    case "$a" in
        mode=*|lang=*|scale=*|fake=*|nets=*|out=*) printf -v "${a%%=*}" '%s' "${a#*=}" ;;
        [0-5]|[0-5]:[0-9]*) pages+=("$a") ;;
        *) echo "panelpreview: unknown argument '$a'" >&2; exit 2 ;;
    esac
done
[ "${#pages[@]}" -gt 0 ] || pages=(0 1 2 3 4 5)
case "$scale" in 1) pct=100 ;; 1.5) pct=150 ;; 2) pct=200 ;; *) echo "panelpreview: scale must be 1|1.5|2" >&2; exit 2 ;; esac
[ -n "$out" ] || out=panelpreview-out
mkdir -p "$out"
out=$(cd "$out" && pwd)

W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
gcc -O2 -Wall -static-pie -fPIE -o "$W/osumrun" "$PREVIEW"/src/*.c || exit 1
bash tools/sync/build.sh "$W/build" 0 paneldemo > "$W/build.log" 2>&1 || { cat "$W/build.log" >&2; exit 1; }
bash "$PREVIEW/fixture.sh" "$W/base" mode="$mode" lang="$lang" fake="$fake" || exit 1
: > "$W/base/etc/uitrace"
[ -z "$nets" ] || printf '%s' "$nets" > "$W/base/etc/qsnetfake"
case ",$fake," in *,wifi,*) export OSUMRUN_FAKE_NET=1 ;; esac
export OSUMRUN_FAKE_HW="$fake" OSUMRUN_ALPHA=1 OSUMRUN_W=1920 OSUMRUN_H=1080 OSUMRUN_SCALE_PCT=$pct OSUMRUN_OUTDIR="$W"

render_page() {
    cp -a "$W/base" "$W/fx-$1"
    OSUMRUN_OUT="panel-$1.pam" timeout 40 "$W/osumrun" "$W/fx-$1" "$W/build/paneldemo.elf" ${1/:/ } > "$out/panel-$1.log" 2>&1
}
for p in "${pages[@]}"; do render_page "$p" & done
wait
python3 -I tools/panelpreview/compose.py "$W" "$out" "$mode" "${pages[@]}"
