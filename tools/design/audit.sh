#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/design/audit.sh -- DESIGN AUDIT (r399): capture.sh with the SHIPPING bar conf (height 40, no labels) and the sea wallpaper, clicks by coordinates.
# (derived from tools/design/capture.sh -- RUNDE OBERFLAECHE: SIEBEN ANSICHTEN, EIN START.
#
#   bash tools/design/capture.sh <ausgabeverzeichnis> [key=value ...]
#
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
export FIRNLIB="$ROOT/lib"
export FIRN_REPO=${FIRN_REPO:-/root/jarvis/projects/u_DiS4in7esMF1/firn}

OUT=${1:?usage: capture.sh <outdir> [key=value ...]}
shift || true

shape=osum
# r402: `startstyle=list` puts /etc/startmenu.conf (`style=list`) on the image: the OLD list window
# of the start menu (the runs that measure the list's rows); empty = the Windows 11 window
startstyle=
# r402: `shadow=on` writes the window shadow switch into /etc/theme.conf (default: off, as shipped)
shadow=
uitrace=no
scheme=day
mode=light
res=1280x800
zweite=""
fs=aus
#
accel=kvm
halt=300   # the guest's own end, only a safety net: tools/lib/vmstop.sh ends the machine with the script
extra=""
nurbau=nein
vorherbild=nein
#
ton=nein
kbd=off
drehbuch=""
lang=en
dark_scheme=""
accent=""
#
uiscale=""
# 04.10.2026 (menu blur bug): the two glass keys of /etc/theme.conf, empty =
# not written (the theme's default, 100 = opaque)
progs="desktop taskbar settings launcher explorer edit sh echo ls cat theme"
for a in "$@"; do
    case "$a" in
        shape=*) shape=${a#*=} ;;
        uitrace=*) uitrace=${a#*=} ;;
        fps=*) fps=${a#*=} ;;
        gpu=*) gpu=${a#*=} ;; # FPS-OV: gpu=vmsvga puts the VMware SVGA card (the present clock needs a driver) instead of the plain VGA
        lang=*) lang=${a#*=} ;;
        dark_scheme=*) dark_scheme=${a#*=} ;;
        uiscale=*) uiscale=${a#*=} ;;
        accent=*) accent=${a#*=} ;;
        clock_lines=*) clock_lines=${a#*=} ;;
        pins=*) pins=${a#*=} ;;
        battfake=*) battfake=${a#*=} ;;
        clock_seconds=*) clock_seconds=${a#*=} ;;
        bar=*) bar=${a#*=} ;;
        scheme=*) scheme=${a#*=} ;;
        startstyle=*) startstyle=${a#*=} ;;
        shadow=*) shadow=${a#*=} ;;
        autologin=*) autologin=${a#*=} ;;
        mode=*) mode=${a#*=} ;;
        res=*) res=${a#*=} ;;
        accel=*) accel=${a#*=} ;;
        progs=*) progs=${a#*=} ;;
        drehbuch=*) drehbuch=${a#*=} ;;
        wallpaper=*) wallpaper=${a#*=} ;;
        halt=*) halt=${a#*=} ;;
        extra=*) extra=${a#*=} ;;
        zweite=*) zweite=${a#*=} ;;
        fs=*) fs=${a#*=} ;;
        nurbau=*) nurbau=${a#*=} ;;
        vorherbild=*) vorherbild=${a#*=} ;;
        ton=*) ton=${a#*=} ;;
        kbd=*) kbd=${a#*=} ;;
        tbextra=*) tbextra=${a#*=} ;;
        *) echo "unknown: $a" >&2; exit 2 ;;
    esac
done
[ -z "$drehbuch" ] && uitrace=yes
[ "${battfake:-}" = ja ] && extra="$extra battfake"
XRES=${res%x*}
YRES=${res#*x}
NOKBD="nokbd"
[ "$kbd" = on ] && NOKBD=""
SKAL=""
if [ -n "$uiscale" ]; then SKAL="uiscale=$uiscale"; fi
echo "uiscale ${uiscale:-1 (Vorgabe)}"

mkdir -p "$OUT"
BUILDD=${DESIGNBUILD:-/tmp/osum-designbuild-$(pwd | md5sum | cut -c1-12)}
mkdir -p "$BUILDD"
OUT=$(cd "$OUT" && pwd)
BUILDD=$(cd "$BUILDD" && pwd)

# ---------------------------------------------------------- 1. bauen
. tools/lib/firnenv.sh
. tools/lib/guestclock.sh
. tools/lib/vmstop.sh
newer=$(find kernel tools/build-kernel.sh -newer "$BUILDD/k0.mb" -print -quit 2>/dev/null || true)
if [ ! -s "$BUILDD/k0.mb" ] || [ -n "$newer" ] || [ -n "${DESIGNREBUILD:-}" ]; then
    ./tools/build-kernel.sh "$BUILDD/k0.mb" > "$BUILDD/k.log" 2>&1 \
        || { echo "FAIL: the kernel does not build"; tail -25 "$BUILDD/k.log"; exit 1; }
fi
echo "kernel $(stat -c%s "$BUILDD/k0.mb") Oktette"

. tools/lib/userprog.sh
up_build_bed "$BUILDD" "${DESIGNREBUILD:-}" $progs || exit 1
echo "programme $(echo $progs | wc -w)"

# ------------------------------------------------------------ 2. Platte
python3 tools/k15/tree.py "$OUT/baum" > "$OUT/baum.log" 2>&1 || exit 1
printf '# taskbar.conf\nedge=bottom\nheight=40\nwidth=104\nautohide=0\nontop=1\nalign=left\nlabels=never\n' \
    > "$OUT/taskbar.conf"
# W3: `bar=win11` measures the bar the IMAGE ships (tools/usbimg/build.sh): 48 points,
# centred, tray with chevron / language / capsule. Opt-in: gates that click the bar by
# coordinates keep the left-aligned bar (the start button moves when the bar is centred).
if [ "${bar:-}" = win11 ] || [ "${bar:-}" = win11left ]; then
    # win11left: the same bar left-aligned, for drehbuecher that click the start button at 24,780
    BAR_ALIGN=center; [ "$bar" = win11left ] && BAR_ALIGN=left
    printf '# taskbar.conf\nedge=bottom\nheight=48\nwidth=104\nautohide=0\nontop=1\nalign=%s\nlabels=never\nclock_year4=1\ntray_language=1\ntray_chevron=1\ntray_group=1\n' "$BAR_ALIGN" \
        > "$OUT/taskbar.conf"
fi
printf 'clock_seconds=%s\nclock_date=1\nclock_weekday=0\nclock_lines=%s\n' \
    "${clock_seconds:-0}" "${clock_lines:-2}" >> "$OUT/taskbar.conf"
printf 'pins=%s\n' "${pins:-certus,explorer,terminal,settings}" \
    >> "$OUT/taskbar.conf"
# `tbextra="tray_demo=101;tray_demochg=0"` adds `;`-separated lines to /etc/taskbar.conf (same as eh6.sh)
[ -n "${tbextra:-}" ] && printf '%s\n' "${tbextra//;/$'\n'}" >> "$OUT/taskbar.conf"
{
  printf '# /etc/theme.conf\nscheme=%s\n' "$scheme"
  [ -n "$dark_scheme" ] && printf 'dark_scheme=%s\n' "$dark_scheme"
  printf 'mode=%s\naccent=%s\nshape=%s\nlight_start=07:00\ndark_start=19:00\n' \
    "$mode" "$accent" "$shape"
  [ -n "$shadow" ] && printf 'shadow=%s\n' "$shadow"
} > "$OUT/theme.conf"
guest_time_conf "$OUT/time.conf"
#
printf 'lang=%s\n' "$lang" > "$OUT/locale.conf"
#
#     bash tools/design/capture.sh /tmp/x uitrace=yes
#
if [ "${uitrace:-no}" = yes ]; then
    printf 'on\n' > "$OUT/uitrace"
else
    rm -f "$OUT/uitrace"
fi
cat > "$OUT/passwd" <<'EOF'
root:x:0:0:root:/users/tester:/bin/sh
tester:x:1000:1000:Tester:/users/tester:/bin/sh
EOF
printf '%s\n' "$lang" > "$OUT/userlocale"

# 163840 blocks (80 MiB): the program set (~45 MB of ELFs plus fonts and the registry) no longer fits the old
# 28 MiB image ("mkfs: the disk is full")
ARGS=(build "$OUT/disk.img" ${AUDIT_DISK_BLOCKS:-163840} --v3 "--inodes=${AUDIT_INODES:-512}" "--time=$(date +%s)" /lib/
      "/lib/mono.ttf=assets/osum-mono.ttf" "/lib/sans.ttf=assets/osum-sans.ttf" "/lib/bold.ttf=assets/osum-sans-bold.ttf"
      "/lib/icons.ttf=assets/osum-icons.ttf" /bin/)
for p in $progs; do ARGS+=("/bin/$p=$BUILDD/$p.elf"); done
ARGS+=("/bin/files@/bin/explorer")
# MINT4: extra image files for one gate (e.g. /etc/welcome.conf=<host file>); unset = unchanged image
[ -n "${AUDIT_MKFS_EXTRA:-}" ] && ARGS+=(${AUDIT_MKFS_EXTRA})
[ "${AUDIT_PROC:-}" = 1 ] && ARGS+=(/proc/ /dev/)
ARGS+=(/mnt/)
ARGS+=(/etc/
       "/etc/theme.conf=$OUT/theme.conf@0644"
       "/etc/time.conf=$OUT/time.conf@0644"
       "/etc/locale.conf=$OUT/locale.conf@0644"
       "/etc/passwd=$OUT/passwd@0644"
       "/etc/taskbar.conf=$OUT/taskbar.conf@0644")
# W-E: fps=on puts the debug.fps switch (config key fps=true in /etc/mouse.conf) on the image
if [ "${fps:-off}" = on ] || [ "${mon:-off}" = on ]; then
    printf '# /etc/mouse.conf\n' > "$OUT/mouse.conf"
    [ "${fps:-off}" = on ] && printf 'fps=true\n' >> "$OUT/mouse.conf"
    [ "${mon:-off}" = on ] && printf 'mon=true\n' >> "$OUT/mouse.conf"
    ARGS+=("/etc/mouse.conf=$OUT/mouse.conf@0644")
fi
# `autologin=tester`: a signed-in session (glogin without a password, everything runs as uid 1000);
# the caller adds glogin to progs= and passes the kernel word for sign-in in extra=
if [ -n "${autologin:-}" ]; then
    printf '%s\n' "$autologin" > "$OUT/autologin"
    printf '%s:x:0:0:99999:7:::\n' "$autologin" > "$OUT/shadow"
    ARGS+=("/etc/autologin=$OUT/autologin@0644" "/etc/shadow=$OUT/shadow@0600")
fi
if [ "$startstyle" = list ]; then
    printf 'style=list\n' > "$OUT/startmenu.conf"
    ARGS+=("/etc/startmenu.conf=$OUT/startmenu.conf@0644")
fi
WALL=${wallpaper:-assets/wallpaper-sea.jpg}
[ -f "$WALL" ] && ARGS+=("/etc/wallpaper=$WALL@0644")
if [ -f "$OUT/uitrace" ]; then
    ARGS+=("/etc/uitrace=$OUT/uitrace@0644")
fi
ARGS+=(/etc/schemas/)
for s in assets/schemes/*.scheme; do
    ARGS+=("/etc/schemas/$(basename "$s" .scheme)=$s@0644")
done
ARGS+=(/etc/shapes/)
for s in assets/shapes/*.shape; do
    ARGS+=("/etc/shapes/$(basename "$s" .shape)=$s@0644")
done
ARGS+=(/etc/themes/)
for s in assets/themes/*.theme; do
    ARGS+=("/etc/themes/$(basename "$s")=$s@0644")
done
if python3 tools/netview/icons.py bauen "$OUT/nvicons" > "$OUT/nvicons.log" 2>&1; then
    ARGS+=(/etc/netview/)
    for q in state-nocarrier state-noip state-noroute state-online \
             mark-filtered mark-faked mark-none sys-faking \
             tile-fake tile-net tile-hide tile-dark tile-power tile-tile; do
        [ -e "$OUT/nvicons/$q" ] && ARGS+=("/etc/netview/$q=$OUT/nvicons/$q")
    done
fi
ARGS+=(/usr/ /usr/share/ /usr/share/locale/
       /usr/share/locale/en/ "/usr/share/locale/en/messages=locale/en/messages"
       /usr/share/locale/de/ "/usr/share/locale/de/messages=locale/de/messages")
[ -e locale/en/icons ] && ARGS+=("/usr/share/locale/en/icons=locale/en/icons")
[ -e locale/de/icons ] && ARGS+=("/usr/share/locale/de/icons=locale/de/icons")
# AUDIT_HOME_OWNER=1: the home belongs to the signed-in person, so a gate can write into it
ARGS+=(/users/ "/users/tester/${AUDIT_HOME_OWNER:+@755:1000:1000}" /users/tester/config/
       "/users/tester/config/locale=$OUT/userlocale@0644")
mkdir -p "$OUT/heim"
printf 'Notizen zur Runde OBERFLAECHE.\n' > "$OUT/heim/notizen.txt"
printf 'a,b,c\n1,2,3\n' > "$OUT/heim/tabelle.csv"
printf 'Ein Brief an Tester.\n' > "$OUT/heim/brief.txt"
ARGS+=("/users/tester/notizen.txt=$OUT/heim/notizen.txt@0644"
       "/users/tester/tabelle.csv=$OUT/heim/tabelle.csv@0644"
       "/users/tester/brief.txt=$OUT/heim/brief.txt@0644")
# X5: ETCFILES=<dir> puts every regular file of <dir> into /etc (the startmenu gate brings the /etc/installed marker)
if [ -n "${ETCFILES:-}" ] && [ -d "$ETCFILES" ]; then
    for ef in "$ETCFILES"/*; do
        [ -f "$ef" ] && ARGS+=("/etc/$(basename "$ef")=$ef@0644")
    done
fi
rm -rf "$OUT/apps"; cp -a assets/apps "$OUT/apps"
#
while read -r z; do ARGS+=("$z"); done < <(bash tools/appreg/args.sh "$OUT/appreg")
while read -r z; do ARGS+=("$z"); done < <(python3 tools/k15/bundle.py "$OUT/apps" "$OUT/buendel" "nur=$progs" 2>/dev/null || true)
while read -r z; do ARGS+=("$z"); done < "$OUT/baum/liste"
# r126: AUDIT_MKFS_EXTRA="/bin/x=/path/x.elf ..." puts extra files on the disk (a stub program for a click test)
# (an entry for a target that is already on the list REPLACES it: mkfs refuses duplicates)
for ex in ${AUDIT_MKFS_EXTRA:-}; do
    case "$ex" in *=*) ;; *) continue ;; esac
    tgt=${ex%%=*}; keep=(); placed=
    # the first entry keeps its place: later second names (`<app>/start@/bin/x`) need the file to exist already
    for a in "${ARGS[@]}"; do
        case "$a" in
            "$tgt="*) if [ -z "$placed" ]; then keep+=("$ex"); placed=1; fi ;;
            *) keep+=("$a") ;;
        esac
    done
    [ -n "$placed" ] || keep+=("$ex")
    ARGS=("${keep[@]}")
done
# AUDIT_SPECS: a file with one mkfs argument per line (many files); last, so it may use every directory above
if [ -n "${AUDIT_SPECS:-}" ]; then mapfile -t specs_ < "$AUDIT_SPECS"; ARGS+=("${specs_[@]}"); fi
bash tools/mkfsfi/mkfs.sh "${ARGS[@]}" > "$OUT/mkfs.log" 2>&1 \
    || { echo "FAILED: mkfs"; tail -25 "$OUT/mkfs.log"; exit 1; }
echo "platte $(stat -c%s "$OUT/disk.img") Oktette"
# ======================================================= RUNDE CLIP-2
#
if [ "${vorherbild:-nein}" = ja ]; then
    cp "$OUT/disk.img" "$OUT/disk.img.vorher"
    echo "vorherbild $(stat -c%s "$OUT/disk.img.vorher") Oktette"
fi
[ "$nurbau" = ja ] && exit 0

# ------------------------------------------------------------ 3. starten
if [ -z "$drehbuch" ]; then
    drehbuch="$OUT/drehbuch.txt"
    cat > "$drehbuch" <<'DREH'
# r835: the start menu is NOT open after boot any more (the launcher comes up hidden; `wigstart` is gone). The old
# script clicked Start twice -- the first click OPENED the menu, the second CLOSED it, and `klickauf start_File Explorer`
# then hit the empty desktop ("explorer: ready" never came). Now state-independent: Esc closes an open menu (a closed
# one ignores it), then ONE click on Start opens it.
warteauf 'launcher: ready' || 240
warteauf 'taskbar: start x=' || 60
warte 1
taste esc
warte 2
foto 01-schreibtisch
klickauf start
warte 2
foto 02-startmenue
#
#
#     launcher: ready
#     launcher: focus lost t=9226 gnade=6335
#     launcher: zugemacht
#     ...
#     osum: syscalls=7 forks=0 execves=0     <- NIE ein Programm
#
#
#
klickauf start_File Explorer
warteauf 'explorer: ready' || 150
warte 3
#
#
#
#
taste esc
warte 1
foto 03-explorer
taste ctrl-shift-n
warte 3
foto 04-dialog
taste esc
warte 2
klickauf netz
warte 3
foto 05-kontrollzentrum
klickauf qsall
warteauf 'settings: ready' || 150
warte 3
foto 06-einstellungen
DREH
fi

SOCK="$OUT/mon.sock"; rm -f "$SOCK" "$OUT/serial.txt"
TONDEV=()
if [ "$ton" = ja ]; then
    extra="$extra audio nosounds"
    TONDEV=(-audiodev none,id=snd0 -device intel-hda
            -device hda-duplex,audiodev=snd0)
fi
ACC=()
if [ "$accel" = kvm ] && [ -r /dev/kvm ] && [ -w /dev/kvm ]; then
    ACC=(-accel kvm -cpu host)
fi
FSFLAG="nofs"
[ "${fs:-aus}" = an ] && FSFLAG="vfs"
PROCFLAG="noproc"
[ "${AUDIT_PROC:-}" = 1 ] && PROCFLAG=""

GPUDEV=(-device "VGA,edid=on,xres=$XRES,yres=$YRES,vgamem_mb=32")
[ "${gpu:-vga}" = vmsvga ] && GPUDEV=(-device vmware-svga,vgamem_mb=32)
ZWEITE=()
if [ -n "$zweite" ]; then
    cp "$zweite" "$OUT/zweite.img"
    ZWEITE=(-drive "file=$OUT/zweite.img,format=raw,if=ide,index=1")
fi
( cd "$BUILDD" && exec env TZ=$GUEST_ZONE timeout ${AUDIT_TIMEOUT:-600} qemu-system-x86_64 "${ACC[@]}" "${GUEST_RTC[@]}" -kernel k0.mb -m ${AUDIT_MEM:-512} ${AUDIT_SMP:+-smp $AUDIT_SMP} \
    -append "$GUEST_TZ gfx fbres=${XRES}x${YRES} osum wm desk wmhold wighalt=$halt $NOKBD nosched $PROCFLAG $FSFLAG lang=$lang $SKAL $extra" \
    -serial "file:$OUT/serial.txt" -display none -no-reboot \
    "${GPUDEV[@]}" \
    -monitor "unix:$SOCK,server,nowait" \
    -drive "file=$OUT/disk.img,format=raw,if=ide,index=0" \
    "${ZWEITE[@]}" \
    "${TONDEV[@]}" \
    ${AUDIT_QEMU_EXTRA:-} \
    -device isa-debug-exit,iobase=0xf4,iosize=0x04 > "$OUT/qemu.log" 2>&1 ) &
PID=$!
i=0
while [ $i -lt 2400 ]; do
    grep -qaE '^wm: (hold|dauer)' "$OUT/serial.txt" 2>/dev/null && break
    kill -0 "$PID" 2>/dev/null || break
    sleep 0.15; i=$((i+1))
done
if ! grep -qaE '^wm: (hold|dauer)' "$OUT/serial.txt" 2>/dev/null; then
    echo "FAIL: the window server never got to 'wm: hold' gekommen"
    tail -20 "$OUT/serial.txt" 2>/dev/null
fi

DRIVE_KERNEL="$BUILDD/k0.mb.elf" python3 -u tools/design/drive.py "$SOCK" "$OUT/serial.txt" "$OUT" "$drehbuch" \
    2>&1 | tee "$OUT/fahren.log"

osum_vm_stop "$PID" "$OUT/serial.txt"
wait "$PID"; RC=$?
rm -f "$SOCK"
echo "qemu exit $RC"
# r837: kernel stack guard hits are never allowed; print the count so callers (tools/kstack/run.sh) can assert it.
echo "kernstapel: $(grep -ac 'KERNEL STACK OVERFLOW' "$OUT/serial.txt" 2>/dev/null) Waechterbrueche"

# ------------------------------------------------------------ 4. PNG
python3 - "$OUT" <<'PY'
import glob, os, sys
from PIL import Image
o = sys.argv[1]
for p in sorted(glob.glob(os.path.join(o, "*.ppm"))):
    im = Image.open(p).convert("RGB")
    q = p[:-4] + ".png"
    im.save(q)
    print("bild %s %dx%d farben=%d"
          % (os.path.basename(q), im.size[0], im.size[1],
             len(im.getcolors(maxcolors=1 << 24) or [])))
PY
exit 0
