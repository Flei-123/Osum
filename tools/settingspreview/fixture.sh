#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/settingspreview/fixture.sh -- the file tree Settings sees under the host runner (what the QEMU audit image holds).
#
#   bash tools/settingspreview/fixture.sh <root-dir> [mode=light|dark] [lang=en|de] [scheme=day] [dark_scheme=midnight]
#                                                    [shape=osum] [accent=] [text=grey|lcd] [fake=wifi]
#
# The list is the one tools/design/audit.sh gives mkfs: fonts, /etc theme and scheme files, locale messages,
# app registry. Run from anywhere; it changes into the repository root.
set -uo pipefail
ROOT_DIR=$(realpath -m "${1:?usage: fixture.sh <root-dir> [key=value ...]}")
shift || true
cd "$(dirname "$0")/../.."
mode=light lang=en scheme=day dark_scheme="" shape=osum accent="" text=grey fake=""
for a in "$@"; do
    case "$a" in
        mode=*|lang=*|scheme=*|dark_scheme=*|shape=*|accent=*|text=*|fake=*) printf -v "${a%%=*}" '%s' "${a#*=}" ;;
        *) echo "fixture: unknown argument $a" >&2; exit 2 ;;
    esac
done
[ "$mode" = dark ] && [ -z "$dark_scheme" ] && dark_scheme=midnight
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
{
    printf '# /etc/theme.conf\nscheme=%s\n' "$scheme"
    [ -n "$dark_scheme" ] && printf 'dark_scheme=%s\n' "$dark_scheme"
    printf 'mode=%s\naccent=%s\nshape=%s\nlight_start=07:00\ndark_start=19:00\n' "$mode" "$accent" "$shape"
} > "$W/theme.conf"
printf '# /etc/time.conf\noffset=120\n' > "$W/time.conf"
printf 'lang=%s\n' "$lang" > "$W/locale.conf"
printf 'root:x:0:0:root:/users/tester:/bin/sh\ntester:x:1000:1000:Tester:/users/tester:/bin/sh\n' > "$W/passwd"
printf '%s\n' "$lang" > "$W/userlocale"
printf '# taskbar.conf\nedge=bottom\nheight=40\nwidth=104\nautohide=0\nontop=1\nalign=left\nlabels=never\n' > "$W/taskbar.conf"
printf 'flat\n' > "$W/setflat"
printf 'virtio-gpu\n' > "$W/gpu"
# fake=wifi: an adapter that is connected to HomeNet-5G and sees three more networks (format: lib/wlan/scanfmt.fi)
printf 'driver=bound iwlwifi\nip=192.168.1.23\nnet HomeNet-5G ch=36 sec=wpa2 rssi=-48\nnet Office ch=6 sec=wpa2 rssi=-58\nnet Fritz-Box-72 ch=11 sec=wpa3 rssi=-67\nnet Cafe Guest ch=1 sec=open rssi=-74\n' > "$W/wlan"
printf 'ssid=HomeNet-5G\npsk=correct-horse-battery\n' > "$W/wlan.conf"
# the QEMU gates run with uitrace=yes: no caret blink, so a picture is deterministic
printf 'on\n' > "$W/uitrace"
{
    echo "/lib/"
    echo "/lib/mono.ttf=assets/osum-mono.ttf"
    echo "/lib/sans.ttf=assets/osum-sans.ttf"
    echo "/lib/bold.ttf=assets/osum-sans-bold.ttf"
    echo "/lib/icons.ttf=assets/osum-icons.ttf"
    echo "/bin/"
    echo "/etc/"
    for f in theme.conf time.conf locale.conf passwd taskbar.conf setflat uitrace; do echo "/etc/$f=$W/$f@0644"; done
    echo "/etc/wallpaper=assets/wallpaper-sea.osym@0644"
    echo "/etc/schemas/"
    for s in assets/schemes/*.scheme; do echo "/etc/schemas/$(basename "$s" .scheme)=$s@0644"; done
    echo "/etc/shapes/"
    for s in assets/shapes/*.shape; do echo "/etc/shapes/$(basename "$s" .shape)=$s@0644"; done
    echo "/etc/themes/"
    for s in assets/themes/*.preset; do echo "/etc/themes/$(basename "$s" .preset)=$s@0644"; done
    echo "/usr/share/locale/en/"
    echo "/usr/share/locale/en/messages=locale/en/messages"
    echo "/usr/share/locale/de/"
    echo "/usr/share/locale/de/messages=locale/de/messages"
    [ -e locale/en/icons ] && echo "/usr/share/locale/en/icons=locale/en/icons"
    [ -e locale/de/icons ] && echo "/usr/share/locale/de/icons=locale/de/icons"
    echo "/users/tester/config/"
    echo "/users/tester/config/locale=$W/userlocale@0644"
    echo "/tmp/"
    echo "/dev/"
    echo "/proc/"
    # The app draws grey text under a hypervisor or on a virtual GPU (kernel/user/uikit/smoothenv.fi): the QEMU gate
    # therefore shows grey text; a /proc/gpu naming virtio gives the preview the same look. text=lcd omits it.
    [ "$text" = grey ] && echo "/proc/gpu=$W/gpu@0644"
    if [ "$fake" = wifi ]; then
        echo "/proc/wlan=$W/wlan@0644"
        echo "/etc/wlan.conf=$W/wlan.conf@0600"
    fi
    echo "/mnt/"
    bash tools/appreg/args.sh "$W/appreg"
} | python3 -I tools/settingspreview/mkfixture.py "$ROOT_DIR"
