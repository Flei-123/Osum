#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate `xdgportalqemu`: a GTK 3 app and an Electron app started through `lxapp start` open the OrientOS file dialog,
# get the chosen file back and raise a visible notification; without portald there is no dialog.
#   XDGPORTAL_WD=<dir>   keep and reuse the prepared guest root (default: a temporary one)
#   XDGPORTAL_OUT=<dir>  keep serial log and screenshots there
#   Run it through /root/jarvis/bin/heavy.
set -uo pipefail
cd "$(dirname "$0")/../.."
HERE=tools/xdgportal
. tools/lib/summary.sh
summary_begin XDGPORTALQEMU
T=$(mktemp -d)
WD=${XDGPORTAL_WD:-$T/wd}
OUT=${XDGPORTAL_OUT:-$T/out}
RUNNER=""
cleanup() {
    summary_guard
    [ -n "$RUNNER" ] && kill "$RUNNER" 2>/dev/null
    rm -rf "$T"
}
trap cleanup EXIT
mkdir -p "$OUT"
pass=0; fail=0
ok() { pass=$((pass + 1)); printf '  OK    %s\n' "$*"; }
bad() { fail=$((fail + 1)); printf '  FAIL  %s\n' "$*"; }
die() { bad "$1"; tail -8 "$2" | sed 's/^/        /'; summary_emit "$pass" "$fail"; exit 1; }
for tool in musl-gcc gcc dpkg-deb socat; do
    command -v "$tool" > /dev/null || { echo "XDGPORTALQEMU: skipped, $tool is missing"; summary_note skipped; exit 0; }
done

[ -r "$WD/spec.txt" ] || bash $HERE/prep.sh "$WD" > "$T/prep.log" 2>&1 || die "guest root" "$T/prep.log"
musl-gcc -static -O2 -nostartfiles -T tools/foreign/osum.ld -Wl,--build-id=none -o "$T/setsess" \
    tools/foreign/start.s tools/foreign/osum_main.c tools/actionbus/setsess.c > "$T/setsess.log" 2>&1 \
    || die "setsess" "$T/setsess.log"

EXTRA="/etc/xd.sh=$HERE/guest/session.sh@755 /bin/setsess=$T/setsess@755"
for dir in /apps/ /apps/gtkdemo.osp/ /apps/elecdemo.osp/; do EXTRA="$EXTRA $dir@755"; done
for app in gtkdemo elecdemo; do EXTRA="$EXTRA /apps/$app.osp/lx.app=$WD/root/apps/$app.osp/lx.app@644"; done
# The dialog's own texts, as a real image carries them.
for dir in /usr/share/locale/ /usr/share/locale/en/; do EXTRA="$EXTRA $dir@755"; done
EXTRA="$EXTRA /usr/share/locale/en/messages=locale/en/messages@644"
printf 'export PATH=/usr/bin:/bin:/usr/sbin:/sbin\nbusybox sh /etc/xd.sh\necho FX-END\n' > "$T/start.sh"
SER=$OUT/ser.txt
SPEC="$WD/spec.txt" GUI=1 GUI_EXTRA="lxapp zenity portald taskbar rm mkdir" DONE=FX-END DRIVE=ahci \
    BLOCKS=${BLOCKS:-3000000} INODES=${INODES:-60000} MEM=${MEM:-4096} SMP=${SMP:-4} TMO=${TMO:-1500} EXTRA="$EXTRA" \
    KARGS="gfx disp wm wmdauer wmshell osum vfs bus keylog script=sh /etc/fx.sh;exit" \
    bash tools/linuxapps/run.sh "$WD" "$T/start.sh" "$OUT" > "$OUT/run.log" 2>&1 &
RUNNER=$!

mon() { printf '%s\n' "$1" | socat -t10 - "UNIX-CONNECT:$OUT/mon.sock" > /dev/null 2>&1; }
await() { # <marker>: false when the guest ended without printing it
    until grep -qaF "$1" "$SER" 2>/dev/null; do
        kill -0 "$RUNNER" 2>/dev/null || return 1
        sleep 2
    done
}
# The picker has no type-ahead. Down stops at the last row, and the two files are the last rows in the order the
# guest created them (gtk.txt, electron.txt), whatever folders the apps add above them.
to_end="key down key down key down key down key down key down key down key down key down key down"
for app in gtk electron; do
    await "XD $app dialog" || break
    sleep 3
    mon "screendump $OUT/$app-dialog.ppm"
    up=""
    [ "$app" = gtk ] && up="key up"
    # shellcheck disable=SC2086
    python3 -I tools/linuxapps/sendkeys.py "$OUT/mon.sock" $to_end $up wait 1 key ret
    await "XD $app notified" || break
    mon "screendump $OUT/$app-notified.ppm"
done
wait "$RUNNER"
RUNNER=""

has() { grep -qaF -- "$1" "$SER" 2>/dev/null; }
check() { if has "$1"; then ok "$2"; else bad "$2 -- '$1' missing"; fi; }
check "XD end" "guest script ran to the end"
# Checks match the messages, not the "XD log" prefix: another writer of the serial line can cut into a line's start.
counter_answers=$(sed -n '/XD counter start/,/XD counter done/p' "$SER" 2>/dev/null | grep -ac 'portald: file dialog\|XDGDEMO gtk picked')
if has "XD counter done" && [ "$counter_answers" = 0 ]; then
    ok "counter-proof: without portald there is no OrientOS dialog answer"
else
    bad "counter-proof: a dialog answered without portald"
fi
for app in gtk:GTK electron:Electron; do
    key=${app%:*} title=${app#*:}
    check "portald: file dialog returned file:///home/tester/$key.txt" "$key: the OrientOS dialog returned the file"
    check "XDGDEMO $key picked=/home/tester/$key.txt content=$key says hello" "$key: the app read the chosen file"
    check "portald: notification: $title picked a file: $key says hello" "$key: the notification reached the system"
    grep -a 'taskbar: toast \[' "$SER" | grep -qF "$title picked a file" && ok "$key: the taskbar showed the toast" || bad "$key: no toast"
done
[ "$fail" -eq 0 ] || { grep -a '^XD' "$SER" | tail -30; grep -a 'user fault' "$SER" | head -3; tail -5 "$OUT/run.log"; }
summary_emit "$pass" "$fail"
