#!/usr/bin/env bash
#
#   bash tools/themestore/build.sh <outdir> [key=value ...]
#
#     preset=<id>       apply this preset's files as the STARTING state
#                       (writes /etc/theme.conf and /etc/taskbar.conf on
#                       the host, out of assets/themes/<id>.preset, with
#                       the same seven keys the system reads)
#     scheme= mode= shape= accent= edge= align=
#                       the individual axes, when no preset is named
#     script=<cmd>      run this in the guest shell instead of the desktop
#     user=<name>       put /users/<name>/config/ on the disk (the
#                       account store lives under it)
#     account=yes|no    whether /etc/passwd maps uid 0 to that user
#     shot=yes|no       take a screenshot of the desktop
#     themes=yes|no     put /etc/themes/ on the disk at all
#     localdir=<dir>    seed /etc/themes.local/ from a host directory
#     extra="..."       extra words on the kernel command line
#     progs="..."       override the program list
#     accel=tcg|kvm     which QEMU accelerator (measured, see the round log)
#
# It prints the numbers a caller asserts on: the QEMU exit code, the
# size of the picture, and every `theme:`, `taskbar:`, `settings:`,
# `wm:` and `desk:` line the run produced.
#
# THE BUILD TREE IS KEYED ON THE WORKING TREE, for the reason round
# PAINT wrote down: two worktrees of this repository sharing one build
# directory produced a "before" screenshot that contained the "after"
# code, and 0 differing pixels was reported as a success.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
. tools/lib/guestclock.sh
. tools/lib/pidkill.sh
. tools/sync/gc.sh   # r278: FIRN_FUNCTION_SECTIONS + ld --gc-sections (OSUM_NO_GC=1 = off)
export FIRNLIB="$(pwd)/lib"

OUT=${1:?usage: build.sh <outdir> [key=value ...]}
shift || true

preset=""
scheme=day
mode=light
lang=de
shape=modern
accent=""
edge=bottom
align=left
script=""
user=root
account=yes
shot=yes
themes=yes
local_dir=""
extra=""
accel=${OSUM_ACCEL:-tcg}
uitrace=no
clicks=""
xscheme=""
xfiles=""
themeline=""   # W-S: one extra line appended to /etc/theme.conf (e.g. transparency=strong)
passwdfile=""
xdirs=""
desk_on=yes
moncmds=""
kbd_on=no
hold_on=yes  # hold=no: no wmhold/wiglong (the desktop keeps running, pulses and halts never); pair with waitfor=<regex>
waitfor=""
qargs=""   # qemu=<args>: extra QEMU arguments (e.g. -device qemu-xhci -device usb-tablet -qmp ...)
hook=""    # hook=<cmd>: run once after the desktop is up (env OUT, SOCK), before warten=/mon=
warten=0
# w-lock: `res=WxH` boots a VGA device of that size (+ `disp fbres=`), `uiscale=N` the UI scale,
# `drive=<script>` runs tools/design/drive.py with that script instead of the plain `mon=` list.
res=""
uiscale=""
drive=""
platte=""
bloecke=32768
mager=no
inodes=""
keep=no
tbconf=""
progs="desktop taskbar settings launcher theme explorer calc zip sh echo ls cat mkdir rm cp diff"
for a in "$@"; do
    case "$a" in
        preset=*) preset=${a#*=} ;;
        scheme=*) scheme=${a#*=} ;;
        mode=*) mode=${a#*=} ;;
        lang=*) lang=${a#*=} ;;
        shape=*) shape=${a#*=} ;;
        accent=*) accent=${a#*=} ;;
        edge=*) edge=${a#*=} ;;
        align=*) align=${a#*=} ;;
        script=*) script=${a#*=} ;;
        user=*) user=${a#*=} ;;
        account=*) account=${a#*=} ;;
        shot=*) shot=${a#*=} ;;
        themes=*) themes=${a#*=} ;;
        localdir=*) local_dir=${a#*=} ;;
        extra=*) extra=${a#*=} ;;
        progs=*) progs=${a#*=} ;;
        accel=*) accel=${a#*=} ;;
        keep=*) keep=${a#*=} ;;
        tbconf=*) tbconf=${a#*=} ;;
        desk=*) desk_on=${a#*=} ;;
        mon=*) moncmds="$moncmds
${a#*=}" ;;
        kbd=*) kbd_on=${a#*=} ;;
        qemu=*) qargs="$qargs ${a#*=}" ;;
        hook=*) hook="${a#*=}" ;;
        hold=*) hold_on=${a#*=} ;;
        waitfor=*) waitfor="${a#*=}" ;;
        warten=*) warten=${a#*=} ;;
        res=*) res=${a#*=} ;;
        uiscale=*) uiscale=${a#*=} ;;
        drive=*) drive=${a#*=} ;;
        platte=*) platte=${a#*=} ;;
        bloecke=*) bloecke=${a#*=} ;;
        mager=*) mager=${a#*=} ;;
        inodes=*) inodes=${a#*=} ;;
        uitrace=*) uitrace=${a#*=} ;;
        xscheme=*) xscheme=${a#*=} ;;
        passwdfile=*) passwdfile="${a#*=}" ;;
        themeline=*) themeline="${a#*=}" ;;
        xfile=*) xfiles="$xfiles ${a#*=}" ;;
        xdir=*) xdirs="$xdirs ${a#*=}" ;;
        click=*) clicks="$clicks ${a#*=}" ;;
        *) echo "unknown option: $a" >&2; exit 2 ;;
    esac
done

# A preset FILE decides the starting state, and it is read by the same
# seven key names the system reads -- not re-typed here.  If it were
# re-typed, a disagreement between the file and this script would look
# like a bug in the operating system.
if [ -n "$preset" ]; then
    P="assets/themes/$preset.preset"
    [ -f "$P" ] || { echo "no such preset: $P"; exit 2; }
    scheme=$(grep -aE "^scheme=" "$P" | tail -1 | cut -d= -f2-)
    mode=$(grep -aE "^mode=" "$P" | tail -1 | cut -d= -f2-)
    shape=$(grep -aE "^shape=" "$P" | tail -1 | cut -d= -f2-)
    accent=$(grep -aE "^accent=" "$P" | tail -1 | cut -d= -f2-)
    edge=$(grep -aE "^edge=" "$P" | tail -1 | cut -d= -f2-)
    align=$(grep -aE "^align=" "$P" | tail -1 | cut -d= -f2-)
fi

# Build dir: ALLTAGBUILD wins; under /root/jarvis/bin/heavy (TMPDIR=/tmp/heavy-run.*, deleted by heavy afterwards) use $TMPDIR/ab so parallel
# runs in one tree cannot disturb each other; otherwise one dir per tree (hash of the working directory).
case "${TMPDIR:-}" in
    /tmp/heavy-run.*) _bd_default="$TMPDIR/ab" ;;
    *) _bd_default="/tmp/osum-alltagbuild-$(pwd | md5sum | cut -c1-12)" ;;
esac
BUILDD=${ALLTAGBUILD:-$_bd_default}
mkdir -p "$BUILDD" "$OUT"

# ---------------------------------------------------------- 1. kernel
newer=$(find kernel tools/build-kernel.sh -newer "$BUILDD/k0.mb" -print -quit 2>/dev/null || true)
if [ ! -s "$BUILDD/k0.mb" ] || [ -n "$newer" ] || [ -n "${ALLTAGREBUILD:-}" ]; then
    ./tools/build-kernel.sh "$BUILDD/k0.mb" > "$BUILDD/k.log" 2>&1 \
        || { echo "FAILED: the kernel does not build"; tail -20 "$BUILDD/k.log"; exit 1; }
fi
echo "kernel $(stat -c%s "$BUILDD/k0.mb") octets"

# -------------------------------------------------------- 2. programs
if [ ! -s "$BUILDD/crt.o" ] || [ -n "${ALLTAGREBUILD:-}" ]; then
    as --64 -o "$BUILDD/crt.o" kernel/user/crt.s 2>"$BUILDD/as.err" \
        || { echo "FAILED: crt.s"; cat "$BUILDD/as.err"; exit 1; }
fi
# A program is not only its own file: every one of these imports wlib,
# wlibc and now vorlage.  The newest file in kernel/user decides for all
# of them -- round LOOK found that out the slow way.
USERNEW=$(bash tools/design/newest-source.sh)
for p in $progs; do
    if [ -s "$BUILDD/$p.elf" ] && [ -z "${ALLTAGREBUILD:-}" ] \
       && [ "$BUILDD/$p.elf" -nt "kernel/user/$p.fi" ] \
       && [ -n "$USERNEW" ] && [ "$BUILDD/$p.elf" -nt "$USERNEW" ]; then
        continue
    fi
    UPROF=""; UCRT="$BUILDD/crt.o"
    grep -qa '^profile app' "kernel/user/$p.fi" && { UPROF=--profile=app; UCRT=""; }
    "$FIRNC" $UPROF $OPTL -c "kernel/user/$p.fi" -o "$BUILDD/$p.o" \
        > "$BUILDD/e-$p" 2>&1 \
        || { echo "FAILED to compile $p"; head -25 "$BUILDD/e-$p"; exit 1; }
    ld $GCS -T kernel/user/user.ld --defsym=USER_ENTRY="_F0.u_start" \
        -o "$BUILDD/$p.elf" $UCRT "$BUILDD/$p.o" 2>"$BUILDD/ld.err" \
        || { echo "FAILED to link $p"; cat "$BUILDD/ld.err"; exit 1; }
    strip --strip-all "$BUILDD/$p.elf"
done
echo "programs $(echo $progs | wc -w)"
CERTUS_REAL=${CERTUS:-}
if [ -z "$CERTUS_REAL" ] && [ "${CERTUS_BUILD:-0}" = 1 ] && [[ " $progs " == *" certus "* ]]; then
    CERTUS_REAL=$(bash tools/certus/ensure.sh 2>"$BUILDD/certus.ensure.log")
fi
if [ -n "$CERTUS_REAL" ] && [ ! -s "$CERTUS_REAL" ]; then
    echo "NOTE: CERTUS=$CERTUS_REAL is empty or missing -- the placeholder is used" >&2
    CERTUS_REAL=""
fi

# ------------------------------------------------------------ 3. disk
python3 tools/k15/tree.py "$OUT/baum" > "$OUT/baum.log" 2>&1 || exit 1

printf '# taskbar.conf -- written by tools/themestore/build.sh\nedge=%s\nheight=28\nwidth=104\nautohide=0\nontop=1\nalign=%s\n' \
    "$edge" "$align" > "$OUT/taskbar.conf"
# r384: a whole taskbar.conf from outside (the Windows 11 look and its tests)
[ -n "$tbconf" ] && cp "$tbconf" "$OUT/taskbar.conf"
printf '# /etc/theme.conf\nscheme=%s\nmode=%s\naccent=%s\nshape=%s\nlight_start=07:00\ndark_start=19:00\n' \
    "$scheme" "$mode" "$accent" "$shape" > "$OUT/theme.conf"
[ -n "$themeline" ] && printf '%s\n' "$themeline" >> "$OUT/theme.conf"
guest_time_conf "$OUT/time.conf"
printf '# /etc/locale.conf\nlang=%s\n' "$lang" > "$OUT/locale.conf"
if [ "$account" = yes ]; then
    printf 'root:x:0:0:root:/users/%s:/bin/sh\n' "$user" > "$OUT/passwd"
else
    # NO ACCOUNT AT ALL: uid 0 is not in /etc/passwd, so `msg.user_path`
    # fails and there is no account store.  This is the case the round
    # promises must still work completely, so it is a case the runner
    # can actually build.
    printf 'nobody:x:65534:65534:nobody:/:/bin/sh\n' > "$OUT/passwd"
fi
printf '%s\n' "$lang" > "$OUT/userlocale"
# r373: a whole /etc/passwd from outside (the sign-in screen's tests need
# accounts with uid >= 1000): passwdfile=<host path>
[ -n "$passwdfile" ] && cp -f "$passwdfile" "$OUT/passwd"

# r373: OFS v3 (`--v3`): a file may hold 2 134 016 octets in format 2, and the
# file manager (with the host's clipboard, password nodes, Shift+Tab) is
# 2 137 632. The stick has been v3 for a long time (tools/usbimg/build.sh).
ARGS=(build "$OUT/disk.img" "$bloecke" --v3)
[ -n "$inodes" ] && ARGS+=("--inodes=$inodes")
ARGS+=(/lib/
      "/lib/mono.ttf=assets/osum-mono.ttf" "/lib/sans.ttf=assets/osum-sans.ttf"
      "/lib/icons.ttf=assets/osum-icons.ttf")
ARGS+=(/bin/)
for p in $progs; do
    if [ "$p" = certus ] && [ -n "$CERTUS_REAL" ]; then
        ARGS+=("/bin/$p=$CERTUS_REAL")
    else
        ARGS+=("/bin/$p=$BUILDD/$p.elf")
    fi
done
case " $progs " in *" explorer "*) ARGS+=("/bin/files@/bin/explorer") ;; esac
ARGS+=(/etc/
       "/etc/theme.conf=$OUT/theme.conf@0644"
       "/etc/time.conf=$OUT/time.conf@0644"
       "/etc/locale.conf=$OUT/locale.conf@0644"
       "/etc/passwd=$OUT/passwd@0644"
       "/etc/taskbar.conf=$OUT/taskbar.conf@0644")
if [ "$uitrace" = yes ]; then
    printf 'on\n' > "$OUT/uitrace"
    ARGS+=("/etc/uitrace=$OUT/uitrace@0644")
fi
if [ "$mager" = no ]; then
ARGS+=(/etc/schemas/)
for s in assets/schemes/*.scheme; do
    ARGS+=("/etc/schemas/$(basename "$s" .scheme)=$s@0644")
done
# An extra scheme from OUTSIDE assets/ -- the counter-check of this
# round needs a scheme that fails, and a scheme that fails has no
# business being shipped in assets/schemes.
if [ -n "$xscheme" ] && [ -f "$xscheme" ]; then
    ARGS+=("/etc/schemas/$(basename "$xscheme" .scheme)=$xscheme@0644")
fi
fi
for d in $xdirs; do
    ARGS+=("$d/")
done
# Loose files into the root, for the import test: `xfile=/name=hostpath`
for f in $xfiles; do
    xspec="${f#*=}"; xmode=0644
    case "$xspec" in *@[0-7][0-7][0-7][0-7]) xmode="${xspec##*@}"; xspec="${xspec%@*}" ;; esac
    ARGS+=("${f%%=*}=$xspec@$xmode")
done
if [ "$mager" = no ]; then
ARGS+=(/etc/shapes/)
for s in assets/shapes/*.shape; do
    ARGS+=("/etc/shapes/$(basename "$s" .shape)=$s@0644")
done
fi
if [ "$themes" = yes ] && [ "$mager" = no ]; then
    ARGS+=(/etc/themes/)
    for s in assets/themes/*.preset; do
        ARGS+=("/etc/themes/$(basename "$s" .preset)=$s@0644")
    done
fi
# A local store that is already populated -- for the "it survived a
# restart" section, which has to boot a SECOND disk carrying what the
# first one wrote.
if [ -n "$local_dir" ] && [ -d "$local_dir" ]; then
    ARGS+=(/etc/themes.local/)
    for s in "$local_dir"/*; do
        [ -f "$s" ] && ARGS+=("/etc/themes.local/$(basename "$s")=$s@0644")
    done
fi
ARGS+=(/usr/ /usr/share/ /usr/share/locale/
       /usr/share/locale/en/ "/usr/share/locale/en/messages=locale/en/messages"
       /usr/share/locale/de/ "/usr/share/locale/de/messages=locale/de/messages")
[ -e locale/en/icons ] && ARGS+=("/usr/share/locale/en/icons=locale/en/icons")
[ -e locale/de/icons ] && ARGS+=("/usr/share/locale/de/icons=locale/de/icons")
if [ "$account" = yes ]; then
    ARGS+=(/users/ "/users/$user/" "/users/$user/config/"
           "/users/$user/config/locale=$OUT/userlocale@0644")
fi
rm -rf "$OUT/apps"
cp -a assets/apps "$OUT/apps"
#
for b in "$OUT/apps"/*.osp; do
    [ -d "$b" ] || continue
    ziel=$(grep -avE '^\s*#' "$b/start.txt" 2>/dev/null | grep -aoE '/bin/[a-z0-9]+' | head -1)
    keep=no
    for p in $progs; do
        [ "/bin/$p" = "$ziel" ] && keep=yes
    done
    [ "$keep" = yes ] || rm -rf "$b"
done
if [ "$mager" = no ]; then
while read -r z; do ARGS+=("$z"); done < <(python3 tools/k15/bundle.py "$OUT/apps" "$OUT/buendel" 2>/dev/null || true)
while read -r z; do ARGS+=("$z"); done < "$OUT/baum/liste"
fi
#
if [ -n "$platte" ]; then
    cp "$platte" "$OUT/disk.img"
    echo "disk $(stat -c%s "$OUT/disk.img") octets (uebernommen von $platte)"
else
bash tools/mkfsfi/mkfs.sh "${ARGS[@]}" > "$OUT/mkfs.log" 2>&1 \
    || { echo "FAILED: mkfs"; tail -20 "$OUT/mkfs.log"; exit 1; }
echo "disk $(stat -c%s "$OUT/disk.img") octets"
fi

# ------------------------------------------------------------ 4. boot
# QEMU's default CPU stops at SSE3, but Firn's vectorised loops use SSE4.1 (pextrq): on it the taskbar and the start menu die
# with an invalid opcode. Haswell is what the update gates boot with.
ACC=(-cpu "${OSUM_CPU:-Haswell}")
[ "$accel" = kvm ] && ACC+=(-accel kvm)
SOCK="$OUT/mon.sock"; rm -f "$SOCK" "$OUT/serial.txt"
KBW=nokbd
[ "$kbd_on" = yes ] && KBW=""
if [ -n "$script" ]; then
    APPEND="osum nokbd nosched noproc nofs script=$script"
    WAITFOR='^kernel: done'
else
    if [ "$desk_on" = yes ]; then
        APPEND="gfx wm wig wigicons desk wmhold wiglong $KBW nosched noproc nofs $extra"
        [ "$hold_on" = no ] && APPEND="gfx wm wig wigicons desk $KBW nosched noproc nofs $extra"
    else
        APPEND="gfx wm wig wigicons wmhold wiglong $KBW nosched noproc nofs $extra"
    fi
    WAITFOR='^wm: hold'
    [ -n "$waitfor" ] && WAITFOR="$waitfor"
fi
VGAARG=(-vga std)
if [ -n "$res" ]; then
    APPEND="$APPEND disp fbres=$res"
    VGAARG=(-device "VGA,edid=on,xres=${res%x*},yres=${res#*x},vgamem_mb=32")
fi
[ -n "$uiscale" ] && [ "$uiscale" != 1 ] && APPEND="$APPEND uiscale=$uiscale"
T0=$(date +%s%N)
TZ=$GUEST_ZONE timeout 420 qemu-system-x86_64 "${ACC[@]}" "${GUEST_RTC[@]}" -kernel "$BUILDD/k0.mb" -m 512 -smp "${OSUM_SMP:-1}" \
    -append "$GUEST_TZ $APPEND" \
    -serial "file:$OUT/serial.txt" -display none -no-reboot "${VGAARG[@]}" \
    -monitor "unix:$SOCK,server,nowait" \
    -drive "file=$OUT/disk.img,format=raw,if=ide,index=0" $qargs \
    -device isa-debug-exit,iobase=0xf4,iosize=0x04 > "$OUT/qemu.log" 2>&1 &
PID=$!
i=0
while [ $i -lt 3200 ]; do
    grep -qaE "$WAITFOR" "$OUT/serial.txt" 2>/dev/null && break
    kill -0 "$PID" 2>/dev/null || break
    sleep 0.15; i=$((i+1))
done
if [ -n "$clicks" ]; then
    # THE CLICKS GO THROUGH THE QEMU MONITOR, and `mouse_move` there is
    # RELATIVE -- see tools/themestore/click.py for why that matters and
    # what it costs to get it wrong.
    python3 tools/themestore/click.py $clicks > "$OUT/mon.txt" 2>"$OUT/click.err"
    python3 tools/wm/monitor.py "$SOCK" "$OUT/mon.txt" > "$OUT/click.log" 2>&1
    sleep 2
fi
[ -n "$hook" ] && OUT="$OUT" SOCK="$SOCK" bash -c "$hook"
[ "$warten" != 0 ] && sleep "$warten"
if [ -n "$moncmds" ]; then
    printf '%s\n' "$moncmds" | grep -v '^$' > "$OUT/mon2.txt"
    python3 tools/wm/monitor.py "$SOCK" "$OUT/mon2.txt" > "$OUT/mon2.log" 2>&1
    sleep 2
fi
if [ -n "$drive" ]; then
    python3 -u tools/design/drive.py "$SOCK" "$OUT/serial.txt" "$OUT" "$drive" > "$OUT/drive.log" 2>&1
fi
if [ -z "$script" ] && [ "$shot" = yes ]; then
    python3 tools/gfx/screenshot.py "$SOCK" "$OUT/desktop.ppm" 25 \
        > "$OUT/shot.log" 2>&1
fi
#
if [ -z "$script" ]; then
    osum_kill_tree "$PID"
fi
wait "$PID"; RC=$?
T1=$(date +%s%N)
rm -f "$SOCK"
echo "qemu exit $RC  accel $accel  wall $(( (T1-T0)/1000000 )) ms"

if [ -s "$OUT/desktop.ppm" ]; then
    python3 - "$OUT" <<'PY'
import sys, os
from PIL import Image
o = sys.argv[1]
im = Image.open(os.path.join(o, "desktop.ppm")).convert("RGB")
im.save(os.path.join(o, "desktop.png"))
print("picture %dx%d colours %d" % (im.size[0], im.size[1],
      len(im.getcolors(maxcolors=1 << 24) or [])))
PY
fi
grep -aE '^(theme|taskbar|desktop|settings|wlib|wm|msg|i18n|shape|desk|vorlage): ' \
    "$OUT/serial.txt" 2>/dev/null | head -220
if [ "$keep" = no ]; then rm -f "$OUT"/*.o 2>/dev/null; fi
exit 0
