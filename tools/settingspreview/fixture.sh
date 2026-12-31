#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/settingspreview/fixture.sh -- the file tree Settings sees under the host runner (what the QEMU audit image holds).
#
#   bash tools/settingspreview/fixture.sh <root-dir> [mode=light|dark] [lang=en|de] [scheme=day] [dark_scheme=midnight]
#                                                    [shape=osum] [accent=] [text=grey|lcd] [fake=wifi] [radius=0..24]
#
# The list is the one tools/design/audit.sh gives mkfs: fonts, /etc theme and scheme files, locale messages,
# app registry. Run from anywhere; it changes into the repository root.
set -uo pipefail
: "${1:?usage: fixture.sh <root-dir> [key=value ...]}"
ROOT_DIR=$(realpath -m "$1")
shift || true
cd "$(dirname "$0")/../.."
. tools/lib/guestclock.sh
mode=light lang=en scheme=day dark_scheme="" shape=osum accent="" text=grey fake="" radius=""
for a in "$@"; do
    case "$a" in
        mode=*|lang=*|scheme=*|dark_scheme=*|shape=*|accent=*|text=*|fake=*|radius=*) printf -v "${a%%=*}" '%s' "${a#*=}" ;;
        *) echo "fixture: unknown argument $a" >&2; exit 2 ;;
    esac
done
[ "$mode" = dark ] && [ -z "$dark_scheme" ] && dark_scheme=midnight
# fake=<list>: hardware the fixture pretends to have (see run.sh); each name is one comma separated word.
has_fake() { case ",$fake," in *",$1,"*) return 0 ;; esac; return 1; }
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
{
    printf '# /etc/theme.conf\nscheme=%s\n' "$scheme"
    [ -n "$dark_scheme" ] && printf 'dark_scheme=%s\n' "$dark_scheme"
    printf 'mode=%s\naccent=%s\nshape=%s\nlight_start=07:00\ndark_start=19:00\n' "$mode" "$accent" "$shape"
    [ -z "$radius" ] || printf 'radius=%s\n' "$radius"
} > "$W/theme.conf"
guest_time_conf "$W/time.conf"
printf 'lang=%s\n' "$lang" > "$W/locale.conf"
printf 'root:x:0:0:root:/users/tester:/bin/sh\ntester:x:1000:1000:Tester:/users/tester:/bin/sh\n' > "$W/passwd"
printf '%s\n' "$lang" > "$W/userlocale"
printf '# taskbar.conf\nedge=bottom\nheight=40\nwidth=104\nautohide=0\nontop=1\nalign=left\nlabels=never\n' > "$W/taskbar.conf"
printf 'virtio-gpu\n' > "$W/gpu"
# fake=wifi: an adapter that is connected to HomeNet-5G and sees three more networks (format: lib/wlan/scanfmt.fi)
printf 'driver=bound iwlwifi\nconn rssi=-48 ssid=HomeNet-5G\nip=192.168.1.23\nnet HomeNet-5G ch=36 sec=wpa2 rssi=-48\nnet Office ch=6 sec=wpa2 rssi=-58\nnet Fritz-Box-72 ch=11 sec=wpa3 rssi=-67\nnet Cafe Guest ch=1 sec=open rssi=-74\n' > "$W/wlan"
# fake=wifi,wifisaved: same scan and saved network, but the kernel reports no connection (no `conn` line)
grep -v '^conn ' "$W/wlan" > "$W/wlansaved"
printf 'ssid=HomeNet-5G\npsk=correct-horse-battery\n' > "$W/wlan.conf"
# fake=wififail (instead of wifi): bound adapter, no link, the kernel names why the last attempt failed (lib/wlanfail/reason.fi)
printf 'auto=1 rc=-5 tries=3 driver=bound fail=eap-no-method status=0\nnet Office ch=6 sec=wpa2-eap rssi=-58\n' > "$W/wlanfail"
# Input devices as /proc/inputdevs prints them: one `hid<slot> kind=<bits>` line per HID device (4 pad, 16 touch, 2 mouse).
hid=0
{
    n=0; for k in touchpad touchscreen mouse; do has_fake "$k" && n=$((n+1)); done
    printf 'i2c_ctrls=0 i2c_devs=0 i2c_hung=0 i2c_aml=0 i2c_tables=0 hid_devs=%d\n' "$n"
    # Same shape as a Surface Laptop 4 (17.12.): a precision touchpad reports kind=6 (mouse + pad) with 0x-prefixed ids, and
    # the surrounding diagnostic lines must not confuse the parser of lib/shell/hwprobe.fi.
    has_fake touchpad && { printf 'slaves=0x3e 0x44\nctrl0 bdf=0x000080 id=0x8086a0d8 state=ok\nhid%d kind=6 vid=0x045e pid=0x09af bus=2 q=0x00\ncand0 bdf=0x000080 ok=1\n' "$hid"; hid=$((hid+1)); }
    has_fake touchscreen && { printf 'hid%d kind=16 vid=056a pid=0002 bus=2 q=00\n' "$hid"; hid=$((hid+1)); }
    has_fake mouse && { printf 'hid%d kind=2 vid=046d pid=c077 bus=1 q=00\n' "$hid"; hid=$((hid+1)); }
} > "$W/inputdevs"
# fake=tpoldconf: the 16-key /etc/touchpad.conf of the first settings writer (Surface, 17.12.), with the unchosen tap2=false
printf '# /etc/touchpad.conf -- written by settings\ntap=true\ntap2=false\ndrag=true\ncorner=true\nnatural=true\nscroll=true\nmomentum=true\npinch=true\nscrollspeed=89\nswipe3=3\nswipe4=1\ntyping=true\nenabled=true\nedge=false\ndraglock=false\nmouseoff=false\n' > "$W/touchpad.conf"
# fake=moldconf: /etc/mouse.conf of the writer before the check box (`accel=0` level); fake=mfalseconf: the box unticked (`accel=false`)
printf '# /etc/mouse.conf -- written by settings\nspeed=100\naccel=0\npointersize=1\nnatural=false\ngestures=false\n' > "$W/mouse-old.conf"
printf '# /etc/mouse.conf -- written by settings\nspeed=100\naccel=false\npointersize=1\nnatural=false\ngestures=false\n' > "$W/mouse-false.conf"
printf 'ps2 present=%d irqs=0 polls=0\n' "$(has_fake mouse && echo 1 || echo 0)" > "$W/inputdiag"
# fake=bt: an adapter with one connected keyboard, a known headset and two devices in range (format: lib/bt/uistate.fi)
printf 'power on\nstate ready\nlink connected C0:11:22:33:44:55 0x0041\nblestate 5\nbonds 2\nblehid 1\ndev C0:11:22:33:44:55 -42 input MX Keys\ndev DE:AD:BE:EF:00:07 -60 computer Office PC\ndev DE:AD:BE:EF:00:08 -66 phone Galaxy S24\nle C0:11:22:33:44:55 random\nbond C0:11:22:33:44:55 1 MX Keys\nbond AA:11:22:33:44:99 0 Travel Mouse\n' > "$W/bluetooth"
printf 'version 1\nmode s3\ns3 1\nlowpower_s0 0\n' > "$W/sleep"
# fake=usbnet: a bound USB network adapter (first line as kernel/fs/procfs/pfsys.fi prints it)
printf 'usbnet: ready mode=1 link=up rx=12 tx=9 err=0 drop=0\n' > "$W/usbnet"
printf 'usb1 port=1 vid=0bda pid=8153 class=00 name=USB Ethernet\n' > "$W/usb"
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
    for f in theme.conf time.conf locale.conf passwd taskbar.conf uitrace; do echo "/etc/$f=$W/$f@0644"; done
    echo "/etc/wallpaper=assets/wallpapers/lake.jpg@0644"
    echo "/etc/wallpapers/"
    echo "/etc/wallpapers/sea.jpg=assets/wallpaper-sea.jpg@0644"
    for f in assets/wallpapers/*.wall assets/wallpapers/*.jpg; do echo "/etc/wallpapers/$(basename "$f")=$f@0644"; done
    echo "/etc/schemas/"
    for s in assets/schemes/*.scheme; do echo "/etc/schemas/$(basename "$s" .scheme)=$s@0644"; done
    echo "/etc/shapes/"
    for s in assets/shapes/*.shape; do echo "/etc/shapes/$(basename "$s" .shape)=$s@0644"; done
    echo "/etc/themes/"
    for s in assets/themes/*.theme; do echo "/etc/themes/$(basename "$s")=$s@0644"; done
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
    if has_fake wifi; then
        echo "/proc/wlan=$W/wlan@0644"
        echo "/etc/wlan.conf=$W/wlan.conf@0600"
    fi
    if has_fake touchpad || has_fake touchscreen || has_fake mouse; then
        echo "/proc/inputdevs=$W/inputdevs@0644"
        echo "/proc/inputdiag=$W/inputdiag@0644"
    fi
    has_fake bt && echo "/proc/bluetooth=$W/bluetooth@0644"
    has_fake wififail && echo "/proc/wlan=$W/wlanfail@0644"
    has_fake wifisaved && echo "/proc/wlan=$W/wlansaved@0644"
    has_fake tpoldconf && echo "/etc/touchpad.conf=$W/touchpad.conf@0644"
    has_fake moldconf && echo "/etc/mouse.conf=$W/mouse-old.conf@0644"
    has_fake mfalseconf && echo "/etc/mouse.conf=$W/mouse-false.conf@0644"
    has_fake sleep && echo "/proc/sleep=$W/sleep@0644"
    has_fake usbnet && echo "/proc/usbnet=$W/usbnet@0644" && echo "/proc/usb=$W/usb@0644"
    echo "/mnt/"
    bash tools/appreg/args.sh "$W/appreg"
} | python3 -I tools/settingspreview/mkfixture.py "$ROOT_DIR"
