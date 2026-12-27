#!/usr/bin/env bash
# Firefox with client-side decoration: boots the guest, takes screenshots through the QEMU monitor and drives the
# caption strip (drag, maximize, minimize, close, edge resize). Verdict: tools/linuxapps/csdcheck.py.
# The guest uses the shipped assets/xfx/user.js. CSD_LEGACY=1 re-creates the old launcher (GTK_CSD=0, system title bar) as the
# counter-probe: no caption buttons. CSD_KARGS adds kernel words (uiscale=2, edid=<hex>) for the 150/200 % runs.
set -uo pipefail
cd "$(dirname "$0")/../.."
WD=${1:?workdir from prep-firefox.sh}
OUT=${2:?outdir}
mkdir -p "$OUT"
SOCK="$OUT/mon.sock"
mon() { printf '%s\n' "$1" | socat -t10 - "UNIX-CONNECT:$SOCK" > /dev/null 2>&1; }
shot() { mon "screendump $OUT/$1.ppm"; sleep 3; }
(
    i=0
    until grep -qa 'wayd: window c=' "$OUT/ser.txt" 2>/dev/null; do sleep 2; i=$((i + 2)); [ "$i" -gt 1500 ] && exit 0; done
    sleep "${CSD_PAINT:-150}"
    shot idle
    [ -n "${CSD_SHOTONLY:-}" ] && exit 0
    bash "${CSD_STEPS:-tools/linuxapps/csdsteps.sh}" "$OUT" "$SOCK"
) &
DP=$!
trap 'kill $DP 2>/dev/null' EXIT
# CSD_THEME=Osum-dark|Osum-light installs the generated GTK theme (tools/gtktheme) and selects it through GTK_THEME;
# CSD_WAIT shortens the guest's final wait. CSD_NOCHROME=1 leaves out the shipped userChrome.css (counter-probe: round buttons);
# CSD_CHROME_FILE=<css> installs another sheet (counter-probe: the old selectors).
# Both reach the guest through the head of its script. The shipped assets/xfx/userChrome.css goes to /usr/share/xfx like on the device.
GUEST_SCRIPT="$OUT/guest-csd-bar.sh"
THEME_EXTRA=""
{
    [ -n "${CSD_WAIT:-}" ] && echo "CSD_WAIT=$CSD_WAIT"
    [ -n "${CSD_LEGACY:-}" ] && echo "CSD_LEGACY=1"
    [ -n "${CSD_THEME:-}" ] && echo "export GTK_THEME=$CSD_THEME"
    cat tools/linuxapps/guest-csd-bar.sh
} > "$GUEST_SCRIPT"
if [ -n "${CSD_THEME:-}" ]; then
    THEME_DIR=/usr/share/themes/$CSD_THEME/gtk-3.0
    THEME_SRC=$PWD/assets/gtktheme/$CSD_THEME
    THEME_EXTRA="/usr/share/themes/@755 /usr/share/themes/$CSD_THEME/@755 $THEME_DIR/@755 $THEME_DIR/gtk.css=$THEME_SRC/gtk-3.0/gtk.css@644"
fi
CHROME_EXTRA="/usr/share/xfx/userChrome.css=${CSD_CHROME_FILE:-$PWD/assets/xfx/userChrome.css}@644"
[ -n "${CSD_NOCHROME:-}" ] && CHROME_EXTRA=""
GUI=1 DONE=FX-END BLOCKS=${BLOCKS:-1000000} TMO=${TMO:-900} MEM=${MEM:-3072} \
    EXTRA="/etc/fx3.sh=$GUEST_SCRIPT@755 /usr/share/xfx/@755 /usr/share/xfx/user.js=$PWD/assets/xfx/user.js@644 $CHROME_EXTRA $THEME_EXTRA" \
    KARGS="gfx disp wm wmdauer wmshell osum vfs bus fremdtrace ${CSD_KARGS:-} script=sh /etc/fx.sh;exit" \
    bash tools/linuxapps/run.sh "$WD" tools/linuxapps/guest-fx3-boot.sh "$OUT"
