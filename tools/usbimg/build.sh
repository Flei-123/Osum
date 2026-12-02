#!/usr/bin/env bash
#
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/sync/gc.sh   # r278: FIRN_FUNCTION_SECTIONS + ld --gc-sections (OSUM_NO_GC=1 = off)
ROOT=$(pwd)
export FIRNLIB="$ROOT/lib"

OUT=${1:-/tmp/usbimg}
. "$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel)/tools/lib/lock.sh" && osum_sperre "$OUT"   # A-024
STUFE=${STUFE:-0}
. tools/lib/firnenv.sh
CC=$FIRNC
LIMINE=${LIMINE_DIR:-/root/jarvis/projects/u_DiS4in7esMF1/orientos/vendor/limine}
ESP_MIB=${ESP_MIB:-0}
ESP_HEADROOM_MIB=${ESP_HEADROOM_MIB:-24}
[ "${HP_STICK:-0}" = 1 ] && : "${BOOT_KERNEL_COPY:=1}"
FS_BLOCKS_DEFAULT=98304
[ "${BOOT_KERNEL_COPY:-0}" = 1 ] && FS_BLOCKS_DEFAULT=114688
[ -n "${FS_BLOCKS:-}" ] && FS_BLOCKS_SET=1
FS_BLOCKS=${FS_BLOCKS:-$FS_BLOCKS_DEFAULT}
[ "${ROOT_SLIM:-0}" = 1 ] && FS_BLOCKS=${FS_BLOCKS_SLIM:-78000}   # see ROOT_SLIM below
FS_INODES_DEFAULT=4096
FS_KARTEN_DEFAULT=1024
[ "${HP_STICK:-0}" = 1 ] && { FS_INODES_DEFAULT=4096; FS_KARTEN_DEFAULT=1024; }
FS_INODES=${FS_INODES:-$FS_INODES_DEFAULT}
FS_KARTEN=${FS_KARTEN:-$FS_KARTEN_DEFAULT}

mkdir -p "$OUT"
#
#   OSUM_BRAND_PRODUCT="Xoffi OS" bash tools/usbimg/build.sh /tmp/bau
#
. tools/lib/brand.sh
. tools/lib/kernel_publish.sh
brand_load . || fehler "editions/standard.conf laesst sich nicht lesen"
RENDERED="$OUT/rendered"
rm -rf "$RENDERED"
for r_ in locale assets/shapes assets/apps; do
    brand_render "$r_" "$RENDERED/$r_" > /dev/null \
        || fehler "brand placeholders in $r_ could not be rendered"
done

# ============================================ ROUND LIVE: TWO IMAGES
#
#   IMAGE_PROFILE=personal  (default) Justin's own test stick and every
#                           acceptance run in this tree: the accounts
#                           `root` and `justin` with the start passwords
#                           below, the normal sign-in screen, and -- if
#                           JARVIS_CONF is given -- his bridge settings.
#   IMAGE_PROFILE=public    the DOWNLOAD image (store.fleitec.com/abbilder,
#                           built ONLY through tools/usbimg/publish.sh).
#                           A live system like a Linux live stick: no
#                           personal account, the generic user `live`
#                           (password `live`) is signed in automatically,
#                           root is locked, the bridge is off and cannot
#                           be switched on at build time, the screen does
#                           not lock by itself, and the boot menu offers
#                           "Install OrientOS" as its second entry.
#
# WHY THE DEFAULT STAYS `personal`: forty acceptance runs in this tree
# build through this script and sign in as `justin`. The public image is
# protected by the ONE way it is published -- publish.sh builds with
# IMAGE_PROFILE=public and refuses to copy an image whose /etc/passwd,
# /etc/shadow or /users/ name anyone but root and live.
IMAGE_PROFILE=${IMAGE_PROFILE:-personal}
case "$IMAGE_PROFILE" in
    dev) IMAGE_PROFILE=personal ;;
    release) IMAGE_PROFILE=public ;;
esac
case "$IMAGE_PROFILE" in
    personal|public) ;;
    *) fehler "IMAGE_PROFILE=$IMAGE_PROFILE (dev/personal or release/public)" ;;
esac
. tools/usbimg/devparts.sh
. tools/unterbau/devstones.sh
DEVSTONES_DEFAULT=${DEVSTONES_DEFAULT:-/root/stones}
DEVTOOLS=${DEVTOOLS:-${HP_STICK:-0}}
if [ -z "${STONES+set}" ] && [ "$IMAGE_PROFILE" = personal ] && [ "$DEVTOOLS" = 1 ] && [ -r "$DEVSTONES_DEFAULT/python3" ]; then STONES=$DEVSTONES_DEFAULT; fi
if [ "$IMAGE_PROFILE" = public ]; then ROOT_FROM_PART=${ROOT_FROM_PART:-0}; fi
# LCSH (LC-006): busybox as /bin/sh. musl's system() and popen() run "/bin/sh -c ..." and Osum's own shell has no -c, so a
# Linux program that starts a command (Firefox helpers, git, make, scripts with #!/bin/sh) needs a POSIX sh at that path.
#   BBSH=1     /bin/sh = busybox (dynamic musl, hard link of /bin/busybox) + /lib/ld-musl-x86_64.so.1; the Osum shell moves to /bin/osh
#              (login shell in /etc/passwd, Terminal window via /bin/term, inittab console, initsh/netlauf boot entries)
#   BBSH=0     /bin/sh stays the Osum shell (the public image, test images)
#   BBSH=auto  (default) 1 for IMAGE_PROFILE=personal when BBDYN and the musl libc exist, else 0
# Cost on the stick: busybox + musl libc, measured in the report (about 1.7 MiB of the free space).
BBDYN=${BBDYN:-/root/bbdyn/busybox}
BBLIBC=${BBLIBC:-assets/musl/ld-musl-x86_64.so.1}
[ -r "$BBLIBC" ] || BBLIBC=/usr/lib/x86_64-linux-musl/libc.so
BBSH=${BBSH:-auto}
if [ "$BBSH" = auto ]; then
    BBSH=0
    [ "$IMAGE_PROFILE" = personal ] && [ -r "$BBDYN" ] && [ -r "$BBLIBC" ] && BBSH=1
fi
if [ "$BBSH" = 1 ]; then
    [ -r "$BBDYN" ] && [ -r "$BBLIBC" ] || { echo "== BBSH=1 but busybox ($BBDYN) or musl libc ($BBLIBC) is missing" >&2; exit 1; }
    LOGIN_SHELL=/bin/osh
else
    LOGIN_SHELL=/bin/sh
fi
if [ "$IMAGE_PROFILE" = public ]; then
    [ -z "${JARVIS_CONF:-}" ] \
        || fehler "JARVIS_CONF gehoert nicht in das oeffentliche Abbild"
    [ -z "${JARVIS_DEVICE_KEY:-}" ] \
        || fehler "JARVIS_DEVICE_KEY gehoert nicht in das oeffentliche Abbild"
    [ -z "${PW_JUSTIN:-}" ] \
        || fehler "PW_JUSTIN gehoert nicht in das oeffentliche Abbild"
    KONTO=${LIVE_USER:-live}
    KONTO_NAME="Live user"
elif [ "${LIVE_ROOT:-0}" = 1 ]; then
    KONTO=root
    KONTO_NAME=root
    AUTOLOGIN=1
    PW_ROOT=''
else
    KONTO=justin
    KONTO_NAME=Justin
fi

IMG="$OUT/${BRAND_FILE}-usb.img"
IMG_ALT="$OUT/${BRAND_SLUG}-usb.img"

ph() { printf '%s\t%s\n' "$SECONDS" "$*" >> "$OUT/phases.log"; }
sagen() { printf '   %s\n' "$*"; ph "$*"; }
fehler() { printf '== %s\n' "$*" >&2; exit 1; }

for w in sgdisk mkfs.vfat mmd mcopy python3; do
    command -v "$w" >/dev/null 2>&1 || fehler "$w fehlt"
done
[ -x "$LIMINE/limine" ] || fehler "limine fehlt: $LIMINE/limine (LIMINE_DIR setzen)"
[ -f "$LIMINE/BOOTX64.EFI" ] || fehler "BOOTX64.EFI fehlt in $LIMINE"
[ -f "$LIMINE/limine-bios.sys" ] || fehler "limine-bios.sys fehlt in $LIMINE"

# ============================================================ 1. Kern
: > "$OUT/phases.log"; ph start
ph firnenv
bash tools/build-kernel.sh "$OUT/osum.mb" --stufe "$STUFE" --product > "$OUT/k.log" 2>&1 \
    || { tail -20 "$OUT/k.log" >&2; fehler "the kernel cannot be built"; }
sagen "kern        $(stat -c%s "$OUT/osum.mb") Oktette"

#     bash tools/mkfsfi/mkfs.sh list <root.img>
#
PROGS=${PROGS:-"desktop taskbar settings launcher explorer netview \
widgetdemo taskmgr installer dualcli locate edit nedit trashbin sh echo ls cat ps uname date df mkdir rm cp mv \
grep head tail wc find du chmod id whoami install opk mount umount sync \
touch true false sleep kill sort uniq rmdir tar \
dhcp netd ping log dmesg klog klogd host ota fsck jsig jarvisctl pollbr reboot shutdown power fas \
glogin lock login passwd su chown idlelock powerd init svc term termfull shasum noise \
orientbus act settingsd axd sntp accountcli devname edition pdfview open store stored mediad presentlog sysinfo hwinv hwprofile massren privacy welcome elevate msgbox runbox cliphist xclip charmap devmgr vplay osk apprights wmplug hotkeyd jarvismini social soclocal melder freunde partyrun bench wlanpersist drvctl lspci pcicfg regdump prphread wlanctl dbgsrv backup recover resetsys oobe screenreader xfx xfxd lxapp vaultd vaultctl vaultprompt vaultui dialogd"}
# ODB=1 (debug build): the debug agent is one more program in /bin
[ "${ODB:-0}" = 1 ] && PROGS="$PROGS odbd"
# the public image has no chat server to reach: no JARVIS Mini binary there
[ "$IMAGE_PROFILE" = personal ] || PROGS=${PROGS// jarvismini/}
if [ "$IMAGE_PROFILE" = public ]; then
    for dev_prog_ in $(devparts prog); do PROGS=" $PROGS "; PROGS=${PROGS// $dev_prog_ / }; done
    PROGS=$(echo $PROGS)
fi
# W-MINI2: the Mini's screenshot key runs /bin/snip (personal stick only)
if [ "$IMAGE_PROFILE" = personal ]; then case " $PROGS " in *" snip "*) ;; *) PROGS="$PROGS snip" ;; esac; case " $PROGS " in *" snipt "*) ;; *) PROGS="$PROGS snipt" ;; esac; fi
case " $PROGS " in *" xfx "*) case " $PROGS " in *" wayd "*) ;; *) PROGS="$PROGS wayd" ;; esac; case " $PROGS " in *" xfxd "*) ;; *) PROGS="$PROGS xfxd" ;; esac ;; esac

APPS=${APPS:-"fetch jarvisd ipprint printd socfleitec rootsctl smbctl netcheck"}
# W-MINI2: the network half of the JARVIS Mini (TLS + login + WebSocket), personal stick only
if [ "$IMAGE_PROFILE" = personal ]; then case " $APPS " in *" jmlink "*) ;; *) APPS="$APPS jmlink" ;; esac; fi

as --64 -o "$OUT/crt.o" kernel/user/crt.s || fehler "crt.s cannot be assembled"
gebaut=""
rc=0
#
. tools/kernel/buildcache.sh
FIRNQ=""
if [ -z "${FIRN_REPO:-}" ]; then
    FIRN_REPO="$OUT/firnpin"; mkdir -p "$FIRN_REPO"
    ln -sfn "$FIRN_TOOLCHAIN/src" "$FIRN_REPO/bin"
    ln -sfn "$FIRN_TOOLCHAIN/lib" "$FIRN_REPO/lib"
fi
for k in "${FIRN_REPO:-}" "$ROOT/../firn" "$ROOT/../../firn"; do
    [ -n "$k" ] && [ -f "$k/bin/firnc1.fi" ] && FIRNQ=$(cd "$k" && pwd) && break
done
firnc_osum_job() {
    local cc_abs rootp
    case "$CC" in /*) cc_abs=$CC ;; *) cc_abs=$ROOT/$CC ;; esac
    rootp=$(cd "$FIRNQ" && pwd -P)
    rm -f "$OUT/firnc-osum.fail"
    if ( cd "$rootp" && ROOT="$rootp" BC_GEBAUT="$FIRN_TOOLCHAIN/COMMIT" BC_LIST_HASH="" FIRNLIB="$rootp/lib" \
            bc_cc "$OUT/firnc-osum.o" bin/firnc1.fi "$cc_abs" ) > "$OUT/firnc-osum.err" 2>&1 \
       && ld $GCS -T kernel/user/user.ld -o "$OUT/firnc.elf" "$OUT/firnc-osum.o" \
            2>> "$OUT/firnc-osum.err"; then
        strip --strip-all "$OUT/firnc.elf"
    else
        echo fail > "$OUT/firnc-osum.fail"
    fi
}
ph progs-start
BUILD_JOBS=$(bc_jobs)
export BC_STATS="$OUT/bcache.log"; : > "$BC_STATS"
bc_prepare "$CC"
JOB_PIDS=()
FIRNC_PID=""
if [ -n "$FIRNQ" ]; then firnc_osum_job & FIRNC_PID=$!; fi
# W-BUILD: the programs compile in parallel (OSUM_BUILD_JOBS, default 6) inside THIS ONE heavy slot, and each
# object goes through the shared cache (tools/kernel/buildcache.sh bc_cc; OSUM_BUILD_CACHE=off = plain compile).
build_prog() {
    local p=$1 PROF="" CRT="$OUT/crt.o"
    if grep -qa '^profile app' "kernel/user/$p.fi"; then
        PROF="--profile=app"
        CRT=""
    fi
    # `-c` only translates, never links (see bc_cc): in profile `app` firnc would otherwise try to link.
    if ! bc_cc "$OUT/$p.o" "kernel/user/$p.fi" "$CC" $PROF $OPTL > "$OUT/$p.err" 2>&1; then
        echo "compile" > "$OUT/$p.fail"; return
    fi
    if ! ld $GCS -T kernel/user/user.ld --defsym=USER_ENTRY="_F$STUFE.u_start" \
            -o "$OUT/$p.elf" $CRT "$OUT/$p.o" 2> "$OUT/$p.lderr"; then
        echo "link" > "$OUT/$p.fail"; return
    fi
    strip --strip-all "$OUT/$p.elf"
}
built_list=""
CERTUS_REAL=${CERTUS:-}
if [ -z "$CERTUS_REAL" ] && [ "${CERTUS_BUILD:-1}" = 1 ] && [[ " $PROGS " == *" certus "* ]]; then
    CERTUS_REAL=$(bash tools/certus/ensure.sh 2>"$OUT/certus.ensure.log")
fi
[ -n "$CERTUS_REAL" ] && [ ! -s "$CERTUS_REAL" ] && { echo "== NOTE: CERTUS=$CERTUS_REAL is empty or missing -- the placeholder is used" >&2; CERTUS_REAL=""; }
[ -n "$CERTUS_REAL" ] && sagen "browser     certus $(stat -c%s "$CERTUS_REAL") Oktette aus $CERTUS_REAL"
if [ -n "$CERTUS_REAL" ] && [ -z "${FS_BLOCKS_SET:-}" ]; then
    FS_BLOCKS=$(( FS_BLOCKS + ($(stat -c%s "$CERTUS_REAL") + 511) / 512 + 4096 ))
fi
for p in $PROGS; do
    [ -f "kernel/user/$p.fi" ] || continue
    rm -f "$OUT/$p.fail"
    if [ "$p" = certus ] && [ -n "$CERTUS_REAL" ]; then
        cp "$CERTUS_REAL" "$OUT/certus.elf"
        built_list="$built_list $p"
        continue
    fi
    while [ "$(jobs -rp | wc -l)" -ge "$((BUILD_JOBS + 1))" ]; do wait -n; done
    build_prog "$p" &
    JOB_PIDS+=($!)
    built_list="$built_list $p"
done

gebaut_app=""
build_app() {
    local p=$1
    if ! FIRNLIB="$ROOT/lib" bc_cc "$OUT/app-$p.o" "kernel/app/$p.fi" "$CC" $OPTL --profile=app \
            > "$OUT/app-$p.err" 2>&1; then
        echo compile > "$OUT/app-$p.fail"; return
    fi
    if ! ld $GCS -T kernel/user/user.ld -o "$OUT/$p.elf" "$OUT/app-$p.o" \
            2> "$OUT/app-$p.lderr"; then
        echo link > "$OUT/app-$p.fail"; return
    fi
    strip --strip-all "$OUT/$p.elf"
}
for p in $APPS; do
    [ -f "kernel/app/$p.fi" ] || continue
    rm -f "$OUT/app-$p.fail"
    while [ "$(jobs -rp | wc -l)" -ge "$((BUILD_JOBS + 1))" ]; do wait -n; done
    build_app "$p" &
    apps_list="${apps_list:-} $p"
    JOB_PIDS+=($!)
done
wait "${JOB_PIDS[@]}"
for p in $built_list; do
    if [ -f "$OUT/$p.fail" ]; then
        if [ "$(cat "$OUT/$p.fail")" = compile ]; then
            echo "== $p: the compiler says no" >&2; head -20 "$OUT/$p.err" >&2
        else
            echo "== $p: the linker says no" >&2; head -12 "$OUT/$p.lderr" >&2
        fi
        rc=1; continue
    fi
    gebaut="$gebaut $p"
done
ph progs-done
[ "$rc" = 0 ] || fehler "die Programme lassen sich nicht bauen"
sagen "programme   $(echo $gebaut | wc -w) Stueck"
for p in ${apps_list:-}; do
    if [ -f "$OUT/app-$p.fail" ]; then
        if [ "$(cat "$OUT/app-$p.fail")" = compile ]; then
            echo "== $p (app): the compiler says no" >&2; head -20 "$OUT/app-$p.err" >&2
            fehler "die Apps lassen sich nicht bauen"
        else
            echo "== $p (app): the linker says no" >&2; head -12 "$OUT/app-$p.lderr" >&2
            fehler "die Apps lassen sich nicht binden"
        fi
    fi
    gebaut="$gebaut $p"
    gebaut_app="$gebaut_app $p"
done
if [ -n "$gebaut_app" ]; then
    asz=0
    for a in $gebaut_app; do asz=$((asz + $(stat -c%s "$OUT/$a.elf"))); done
    sagen "apps        $(echo $gebaut_app | wc -w) Stueck ($asz Oktette, TLS 1.3)"
fi

if [ -n "$FIRNQ" ]; then
    wait "$FIRNC_PID"   # the background firnc compile (started with the programs) is done
    if [ ! -f "$OUT/firnc-osum.fail" ]; then
        gebaut="$gebaut firnc"
        sagen "uebersetzer $(stat -c%s "$OUT/firnc.elf") Oktette (firnc aus $FIRNQ)"
    else
        echo "== firnc cannot be built for Osum" >&2
        head -8 "$OUT/firnc-osum.err" >&2
        fehler "der Uebersetzer laesst sich nicht fuer den Stick bauen"
    fi
else
    echo "== NOTE: no Firn tree found, /bin/firnc is missing in the image" >&2
fi

ph firnc-osum-done
python3 tools/netview/icons.py bauen "$OUT/icons" > "$OUT/icons.log" 2>&1 \
    || { tail -10 "$OUT/icons.log" >&2; fehler "die Symbole lassen sich nicht bauen"; }
SYMBOLE="state-nocarrier state-noip state-noroute state-online \
mark-filtered mark-faked mark-none sys-faking tile-fake tile-net tile-hide tile-dark tile-power tile-tile"
sagen "symbole     $(echo $SYMBOLE | wc -w) Stueck nach /etc/netview/"

python3 tools/k15/tree.py "$OUT/baum" > "$OUT/baum.log" 2>&1 \
    || fehler "tools/k15/tree.py fehlgeschlagen"

if [ "$KONTO" = root ]; then
    printf 'root:x:0:0:root:/:%s\n' "$LOGIN_SHELL" > "$OUT/passwd"
else
    printf 'root:x:0:0:root:/:%s\n%s:x:1000:1000:%s:/users/%s:%s\n' \
        "$LOGIN_SHELL" "$KONTO" "$KONTO_NAME" "$KONTO" "$LOGIN_SHELL" > "$OUT/passwd"
fi

# ============================================== LOGIN ROUND
# /etc/shadow, /etc/group, /etc/login.conf, /etc/sperre.conf
#
#     bash tools/mkfsfi/mkfs.sh list root.img | grep shadow   ->  nothing
#
PW_RUNDEN=$(sed -n 's/^const KOSTEN: u64 = \([0-9]*\).*/\1/p' kernel/user/pw.fi | head -1)
[ -n "$PW_RUNDEN" ] || fehler "die Rundenzahl steht nicht in kernel/user/pw.fi"
# ROUND LIVE: on the public image root is LOCKED (`!` is no hash, so
# check_hash says no to every password) and the one account is `live` /
# `live` -- the password is printed on the download page and is no secret;
# it only exists so the lock screen and `su` have something to ask for.
if [ "$IMAGE_PROFILE" = public ]; then
    PW_ROOT='!'
    PW_KONTO=${LIVE_PW:-live}
else
    PW_ROOT=${PW_ROOT-osumroot}
    PW_KONTO=${PW_JUSTIN:-startkennwort}
fi
python3 - "$OUT" "$PW_RUNDEN" "$PW_ROOT" "$PW_KONTO" "$KONTO" <<'PYEOF'
import binascii, hashlib, os, sys
d, it, pr, pj, konto = sys.argv[1], int(sys.argv[2]), sys.argv[3], sys.argv[4], sys.argv[5]

def rec(pw):
    if pw == '!':
        return '!'
    if pw == '':
        return ''
    salt = os.urandom(8)
    dk = hashlib.pbkdf2_hmac('sha256', pw.encode(), salt, it, 32)
    return "$osum1$%d$%s$%s" % (it, binascii.hexlify(salt).decode(),
                                binascii.hexlify(dk).decode())

with open(d + "/shadow", "w") as f:
    f.write("root:%s:0:0:99999:7:::\n" % rec(pr))
    if konto != "root":
        f.write("%s:%s:0:0:99999:7:::\n" % (konto, rec(pj)))

with open(d + "/group", "w") as f:
    f.write("root:x:0:\n")
    if konto != "root":
        f.write("%s:x:1000:\n" % konto)
PYEOF
chmod 600 "$OUT/shadow"

printf '# /etc/login.conf -- die Anmeldung.\n# verzoegerung_ms: die erste Wartezeit nach einem Fehlversuch.\n#   Sie VERDOPPELT sich mit jedem weiteren und ist bei einer Minute\n#   gedeckelt. max_versuche gilt nur fuer die Anmeldung am Terminal.\nverzoegerung_ms=1000\nmax_versuche=3\n# runden: der Kostenfaktor fuer NEUE Kennwoerter (passwd).\nrunden=%s\n' \
    "$PW_RUNDEN" > "$OUT/login.conf"

printf '# /etc/sperre.conf -- der Sperrbildschirm.\n# leerlauf: Sekunden ohne Eingabe, nach denen von selbst gesperrt\n#   wird. 0 schaltet den Waechter ab.\nleerlauf=%s\n' \
    "${SPERRE_LEERLAUF:-$([ "$IMAGE_PROFILE" = public ] || [ "${AUTOLOGIN:-0}" = 1 ] && echo 0 || echo 600)}" > "$OUT/sperre.conf"
# ROUND LIVE: /etc/autologin -- ONLY on the public image. glogin signs
# the user named there in once per boot (kernel/user/glogin.fi,
# auto_anmelden).
rm -f "$OUT/autologin"
if [ "$IMAGE_PROFILE" = public ] || [ "${AUTOLOGIN:-0}" = 1 ]; then
    printf '%s\n' "$KONTO" > "$OUT/autologin"
fi

sagen "profil      $IMAGE_PROFILE"
if [ "$IMAGE_PROFILE" = public ]; then
    sagen "konten      2 (root gesperrt, $KONTO), PBKDF2 $PW_RUNDEN Runden, automatisch angemeldet: $KONTO"
    sagen "            Kennwort $KONTO='$PW_KONTO' (Live-System, steht auf der Downloadseite)"
else
    if [ "$KONTO" = root ]; then
        sagen "konten      1 (root, no password), automatisch angemeldet: root"
    else
        sagen "konten      2 (root, $KONTO), PBKDF2 $PW_RUNDEN Runden, Salz je Konto zufaellig"
        sagen "            Anfangskennwort $KONTO='$PW_KONTO' root='$PW_ROOT' -- mit passwd aendern"
    fi
fi
printf '# taskbar.conf\nedge=bottom\nheight=48\nwidth=104\nautohide=0\nontop=1\nalign=center\nlabels=never\nclock_seconds=0\nclock_date=1\nclock_weekday=0\nclock_lines=2\nclock_year4=1\ntray_language=1\ntray_chevron=1\ntray_group=1\n' \
    > "$OUT/taskbar.conf"
# ROUND LIVE: on the public stick "Install OrientOS" is pinned first --
# the one thing a live stick is for, visible without opening a menu.
if [ "$IMAGE_PROFILE" = public ]; then
    printf 'pins=installer,explorer,terminal,settings\n' >> "$OUT/taskbar.conf"
fi
#
printf '# /etc/module.conf -- name=an,anker,dx,dy\nuhr=1,1,16,16\nspeicher=1,1,16,56\ncpu=1,1,16,96\ntaste=280\n' \
    > "$OUT/module.conf"

printf '# /etc/trash.conf -- the limit of the trash.\n# limit=<MiB>: when exceeded the OLDEST goes first, until it fits again.\nlimit=512\n' \
    > "$OUT/trash.conf"

#     /etc/theme.conf   scheme=, mode=, shape=
#     /etc/schemas/     die Farbschemata
#     /etc/shapes/      die Formsaetze (osum.shape: radius_window=8)
#     /etc/themes/      die fertigen Voreinstellungen
#
THEMA=${THEMA:-tageslicht}
lies_preset() {
    grep -a "^$1=" "assets/themes/$THEMA.preset" 2>/dev/null \
        | head -1 | cut -d= -f2-
}
T_SCHEME=$(lies_preset scheme); T_SCHEME=${T_SCHEME:-day}
T_MODE=$(lies_preset mode);     T_MODE=${T_MODE:-light}
T_SHAPE=$(lies_preset shape);   T_SHAPE=${T_SHAPE:-osum}
T_ACCENT=$(lies_preset accent)
#
T_DSCHEME=$(lies_preset dark_scheme)
{
  printf '# /etc/theme.conf -- Runde FARBE (MERGE-10)\nscheme=%s\n' "$T_SCHEME"
  [ -n "$T_DSCHEME" ] && printf 'dark_scheme=%s\n' "$T_DSCHEME"
  printf 'mode=%s\naccent=%s\nshape=%s\nlight_start=07:00\ndark_start=19:00\n' \
    "$T_MODE" "$T_ACCENT" "$T_SHAPE"
} > "$OUT/theme.conf"
#
T_ACC_EFF="$T_ACCENT"
T_ACC_HER="vorlage"
if [ -z "$T_ACC_EFF" ]; then
    T_ACC_HER="schema $T_SCHEME"
    T_ACC_EFF=$(grep -a "^accent=" "assets/schemes/$T_SCHEME.scheme" 2>/dev/null \
        | head -1 | cut -d= -f2-)
fi
sagen "thema       $THEMA (scheme=$T_SCHEME dark_scheme=${T_DSCHEME:--} mode=$T_MODE shape=$T_SHAPE accent=${T_ACCENT:--})"
sagen "akzent      #${T_ACC_EFF:-??} (aus ${T_ACC_HER}) -- das ist die Farbe, die aktive Kacheln, Auswahl und Fokusring tragen"

cat > "$OUT/netlauf.sh" <<'EOFNL'
echo "=================================================="
echo "  OSUM NETWORK SELF-RUN -- without keyboard, without mouse"
echo "=================================================="
echo "-- 1. Adresse holen (dhcp)"
dhcp
echo "-- 2. was dabei herausgekommen ist"
cat /etc/resolv.conf
echo "-- 3. Namen aufloesen: store.fleitec.com"
host store.fleitec.com
echo "-- 4. holen: https://store.fleitec.com/index.json"
fetch https://store.fleitec.com/index.json
echo "-- 5. look for a new version"
ota search
echo "=================================================="
echo "  END OF THE NETWORK SELF-RUN"
echo "=================================================="
EOFNL
# ===================================================== RUNDE ECHTHARDWARE-2
#
printf 'de\n' > "$OUT/locale-de"

ROOTS=${OTA_ROOTS:-}
if [ -z "$ROOTS" ]; then
    if python3 tools/hwnet/mkroots.py "$OUT/roots.pem" > "$OUT/roots.log" 2>&1; then
        ROOTS="$OUT/roots.pem"
    fi
fi
if [ -n "$ROOTS" ] && [ -s "$ROOTS" ]; then
    sagen "wurzeln     $(stat -c%s "$ROOTS") Oktette, $(grep -c 'BEGIN CERT' "$ROOTS") Wurzeln"
else
    sagen "wurzeln     KEINE -- /bin/fetch wird nichts vertrauen"
fi

STORE=${STORE_URL:-$BRAND_FEED}
if [ -n "${OTA_CONF:-}" ] && [ -s "${OTA_CONF}" ]; then
    [ "$OTA_CONF" -ef "$OUT/ota.conf" ] || cp -f "$OTA_CONF" "$OUT/ota.conf"
else
    cat > "$OUT/ota.conf" <<EOFOTA
source=$STORE/aktuell
interval=3600
auto=true
timeout=120
EOFOTA
    [ "${HP_STICK:-0}" = 1 ] && echo "channel=dev" >> "$OUT/ota.conf"
fi
sagen "ota.conf    source=$(grep -a "^source=\|^quelle="  "$OUT/ota.conf" | head -1 | cut -d= -f2-)"

KEY=${OTA_KEY:-}
if [ -z "$KEY" ] && [ -s "${STORE_DIR:-/srv/store}/osum/aktuell/schluessel.pub" ]; then
    KEY="${STORE_DIR:-/srv/store}/osum/aktuell/schluessel.pub"
fi
printf '%08d\n' "${OTA_KGEN:-0}" > "$OUT/SCHLUESSELGEN"
FEED_FASSUNG=$(bash tools/usbimg/feedrev.sh "${STORE_DIR:-/srv/store}/osum/aktuell/VERZEICHNIS" "$STORE")
if [ -z "${OTA_FASSUNG:-}" ] && [ -z "$FEED_FASSUNG" ]; then
    printf '== WARNING: feed revision unknown, FASSUNG 0: the OTA service will install the feed packages over this image (set OTA_FASSUNG)\n' >&2
fi
FASSUNG_STAMP=${OTA_FASSUNG:-${FEED_FASSUNG:-0}}
printf '%08d\n' "$FASSUNG_STAMP" > "$OUT/FASSUNG"
sagen "FASSUNG    $FASSUNG_STAMP (feed ${FEED_FASSUNG:-unknown})"
# SELFUPDATE (SU-2): the OS-readable system version. /system/SYSVERSION = build number
# (commit count of the tree, 8 digits + newline, only ever grows: rollback guard of
# `ota system`); /etc/osversion = the same as text with commit + UTC build time.
SYS_BUILD=${SYS_BUILD:-$(git rev-list --count HEAD 2>/dev/null || echo 0)}
SYS_COMMIT=$(git rev-parse --short=7 HEAD 2>/dev/null || echo unknown)
printf '%08d\n' "$SYS_BUILD" > "$OUT/SYSVERSION"
printf '%s build %s (%s) %s\n' "$BRAND_PRODUCT" "$SYS_BUILD" "$SYS_COMMIT" "$(date -u +%Y-%m-%dT%H:%MZ)" > "$OUT/osversion"

if [ "$IMAGE_PROFILE" = personal ]; then
    JARVIS_CONF=${JARVIS_CONF:-assets/jarvis/permissions-hp.conf}
fi
if [ "${HP_STICK:-0}" = 1 ] && [ "$IMAGE_PROFILE" = personal ]; then
    JARVIS_DEVICE_KEY=${JARVIS_DEVICE_KEY:-${JARVIS_ABB:-/root/abbilder}/hp-device.key}
fi
if [ -n "${JARVIS_CONF:-}" ] && [ -s "${JARVIS_CONF}" ]; then
    cp -f "$JARVIS_CONF" "$OUT/permissions.conf"
else
    cat > "$OUT/permissions.conf" <<'EOFJ'
# /etc/jarvis/permissions.conf -- what the JARVIS helper may do on THIS device.
#
# Re-read before EVERY request. Anything not listed is not allowed.
#
# server          = <ip>:<port>        where the helper connects to (outbound only)
# servername      = <name>             name the server certificate must carry
# roots           = /etc/ssl/roots.pem trusted roots
# commands        = yes|no             may programs run
# command_allowed = /bin/echo          and WHICH (one line per program)
# screenshot      = yes|no             (plus `jarvisctl screenshot` on the device)
# input           = yes|no             remote keyboard/mouse
# sysinfo         = yes|no
# read            = /var/jarvis/       paths that may be read
# write           = /var/jarvis/
# list            = /var/jarvis/
# max_output      = 4096
# max_file        = 8192
#
# FACTORY DEFAULT: EVERYTHING OFF. No server, the helper stays silent.
commands   = no
screenshot = no
sysinfo    = no
input      = no
roots      = /etc/ssl/roots.pem
EOFJ
fi

# ================================================== 4. the file system
# W-E (17.10.2026): THE "Date modified" COLUMN SHOWED "--" FOR EVERY SHIPPED FILE. mkfs.py stamps all three times of every file with
# NULL unless `--time=<seconds>` is given (a build must be reproducible, so never "now"), and expmodell prints 0 as "--". The stamp is
# the commit time of the checkout: the same commit gives the same bytes, and the column shows a real date. FS_TIME overrides it.
FS_TIME=${FS_TIME:-$(git log -1 --format=%ct 2>/dev/null)}
case "$FS_TIME" in ''|*[!0-9]*) FS_TIME=1760000000 ;; esac
ARGS=(build "$OUT/root.img" "$FS_BLOCKS" --v3 "--time=$FS_TIME"
      "--inodes=$FS_INODES" "--karten=$FS_KARTEN")
#
ARGS+=(/lib/
       "/lib/mono.ttf=assets/osum-mono.ttf"
       "/lib/sans.ttf=assets/osum-sans.ttf"
       "/lib/bold.ttf=assets/osum-sans-bold.ttf"
       # DD / PDFVIEW: the serif faces (Liberation Serif, SIL OFL; assets/LICENSE-OFL-liberation.txt),
       # loaded by fuiglyph on the first ask of ROLE_SERIF -- only the PDF viewer asks
       "/lib/serif.ttf=assets/osum-serif.ttf"
       "/lib/serifb.ttf=assets/osum-serif-bold.ttf"
       # G-009 / r1084: the fallback faces (DejaVu Sans cut, Noto Emoji cut; assets/src/README.md), loaded by fuiglyph on the first
       # code point the sans lacks -- arrows, Latin Extended, Greek/Cyrillic, Emoji. ~0.8 MB of the stick.
       "/lib/symbols.ttf=assets/osum-symbols.ttf"
       "/lib/emoji.ttf=assets/osum-emoji.ttf"
       "/lib/icons.ttf=assets/osum-icons.ttf")
ARGS+=(/bin/)
for p in $gebaut; do
    if [ "$BBSH" = 1 ] && [ "$p" = sh ]; then ARGS+=("/bin/osh=$OUT/sh.elf"); continue; fi
    case "$p" in
        install|installer) [ "${NOSUID:-0}" = 1 ] && ARGS+=("/bin/$p=$OUT/$p.elf") || ARGS+=("/bin/$p=$OUT/$p.elf@4755") ;;
        *) ARGS+=("/bin/$p=$OUT/$p.elf") ;;
    esac
done
if [ "$BBSH" = 1 ]; then
    # /bin/sh is a second name (hard link) of /bin/busybox: one copy on the stick; applet = basename of argv[0] = "sh" -> ash
    ARGS+=("/lib/ld-musl-x86_64.so.1=$BBLIBC" "/bin/busybox=$BBDYN" "/bin/sh@/bin/busybox")
    sagen "busybox     /bin/sh = busybox ($(stat -c%s "$BBDYN") + musl $(stat -c%s "$BBLIBC") Oktette), Osum-Shell = /bin/osh"
fi
ARGS+=("/bin/files@/bin/explorer")
#
printf '# /etc/locale.conf -- the system default language.\n# A user who has chosen one overrides this in\n# /users/<name>/config/locale; the settings program writes only there.\nlang=de\n' \
    > "$OUT/locale.conf"
ARGS+=(/etc/ "/etc/passwd=$OUT/passwd"
       "/etc/shadow=$OUT/shadow"
       "/etc/group=$OUT/group"
       "/etc/login.conf=$OUT/login.conf"
       "/etc/sperre.conf=$OUT/sperre.conf"
       "/etc/taskbar.conf=$OUT/taskbar.conf"
       "/etc/module.conf=$OUT/module.conf"
       "/etc/trash.conf=$OUT/trash.conf"
       "/etc/theme.conf=$OUT/theme.conf"
       "/etc/locale.conf=$OUT/locale.conf"
       "/etc/netlauf.sh=$OUT/netlauf.sh")
. tools/lib/tiers.sh
tiers_validate || exit 2
mapfile -t TIER_ARGS < <(tiers_stage_args "$OUT")
[ "${#TIER_ARGS[@]}" -gt 0 ] && ARGS+=("${TIER_ARGS[@]}")
sagen "driver tiers $DRIVER_TIERS"
# r383: THE DEFAULT WALLPAPER (Justin's photo of the sea at sunset, 480x270,
# assets/WALLPAPER-SEA.txt): the desktop paints it, the lock screen and the
# sign-in screen paint it blurred. The user's own picture (settings) replaces
# the same file. IMAGE_NO_WALLPAPER=1 leaves it out (the gradient of the scheme).
if [ "${IMAGE_NO_WALLPAPER:-0}" != "1" ] && [ -f assets/wallpaper-sea.osym ]; then
    ARGS+=("/etc/wallpaper=assets/wallpaper-sea.osym@0644")
    echo "   wallpaper  assets/wallpaper-sea.osym (the sea)"
fi
ARGS+=(/etc/wallpapers/)
for w_ in assets/wallpapers/*.wall; do
    [ -f "$w_" ] && ARGS+=("/etc/wallpapers/$(basename "$w_")=$w_@0644")
done
#
#     let fdt: u64 = io.open("/etc/uitrace", 0)
#     if !ulib.bad(fdt) { s_dbg = 1 }
#
if [ "${UITRACE:-0}" = "1" ]; then
    : > "$OUT/uitrace"
    ARGS+=("/etc/uitrace=$OUT/uitrace")
    echo "   uitrace    AN -- die Oberflaeche meldet (qs:, taskbar:)"
fi
# ROUND LOGIN-2: /etc/uiblink -- the caret blinks even with /etc/uitrace
# (without it a measuring run keeps the caret steady; see wlib.blink_setup).
if [ "${UIBLINK:-0}" = "1" ]; then
    : > "$OUT/uiblink"
    ARGS+=("/etc/uiblink=$OUT/uiblink")
    echo "   uiblink    ON -- the insertion mark blinks in the measuring run too"
fi
ARGS+=(/etc/schemas/)
for s_ in assets/schemes/*.scheme; do
    ARGS+=("/etc/schemas/$(basename "$s_" .scheme)=$s_")
done
ARGS+=(/etc/shapes/)
for s_ in "$RENDERED"/assets/shapes/*.shape; do
    ARGS+=("/etc/shapes/$(basename "$s_" .shape)=$s_")
done
ARGS+=(/etc/themes/)
for s_ in assets/themes/*.preset; do
    ARGS+=("/etc/themes/$(basename "$s_" .preset)=$s_")
done
python3 -I tools/brand/editionprofile.py . "$OUT/editions" || exit 2
ARGS+=(/etc/editions/ "/etc/editions/index=$OUT/editions/index")
for e_ in $(cat "$OUT/editions/index"); do
    ARGS+=("/etc/editions/$e_/" "/etc/editions/$e_/edition.conf=$OUT/editions/$e_/edition.conf")
done
[ -f assets/wallpaper-sea.osym ] && ARGS+=("/etc/wallpapers/sea.osym=assets/wallpaper-sea.osym@0644")
ARGS+=(/etc/netview/)
for q in $SYMBOLE; do ARGS+=("/etc/netview/$q=$OUT/icons/$q"); done
ARGS+=(/usr/ /usr/share/ /usr/share/locale/
       /usr/share/locale/en/ "/usr/share/locale/en/messages=$RENDERED/locale/en/messages"
       /usr/share/locale/de/ "/usr/share/locale/de/messages=$RENDERED/locale/de/messages")
ARGS+=(/usr/share/hwdata/)
for hw_ in pci.ids usb.ids acpi.ids COPYING SOURCES; do ARGS+=("/usr/share/hwdata/$hw_=assets/hwdata/$hw_"); done
rm -rf "$OUT/appreg"
python3 -I tools/appreg/build.py "$PWD" "$OUT/appreg" > "$OUT/appreg.log" 2>&1 || { echo "appreg registry failed"; tail -5 "$OUT/appreg.log"; exit 1; }
while read -r reg_spec_; do ARGS+=("$reg_spec_"); done < <(bash tools/appreg/specs.sh "$OUT/appreg")
if [[ " $PROGS " == *" wayd "* ]]; then
    mkdir -p "$OUT/wayd-km"
    python3 tools/wayland/genkeys.py --keymaps "$OUT/wayd-km" > "$OUT/wayd-km.log" 2>&1 || { echo "wayd keymaps failed"; tail -5 "$OUT/wayd-km.log"; exit 1; }
    ARGS+=(/usr/share/wayd/ "/usr/share/wayd/keymap-us.xkb=$OUT/wayd-km/keymap-us.xkb" "/usr/share/wayd/keymap-de.xkb=$OUT/wayd-km/keymap-de.xkb")
fi
#
#     bash tools/mkfsfi/mkfs.sh list root.img | grep /users/
#         /users/ /users/root/ /users/root/config/ ...
#         (no /users/justin)
#
ARGS+=(/users/ /users/root/ /users/root/config/
       "/users/root/config/locale=$OUT/locale-de"
       )
if [ "$KONTO" != root ]; then
    ARGS+=("/users/$KONTO/@0700:1000:1000" "/users/$KONTO/config/@0700:1000:1000")
fi
if [ -f "$OUT/autologin" ]; then
    ARGS+=("/etc/autologin=$OUT/autologin")
fi
# r309: Limine's BIOS stages for the INSTALLER (kernel/user/instkern.fi embeds
# stage 1/2 into the GPT it writes, the installer copies stage 3 to the EFI
# partition). limine-bios-hdd.bin is not shipped as a file by Limine; it is the
# C array in limine-bios-hdd.h, the same bytes `limine bios-install` embeds.
python3 - "$LIMINE/limine-bios-hdd.h" "$OUT/limine-hdd.bin" <<'PYHDD' || fehler "limine-hdd.bin could not be made"
import re, sys
t = open(sys.argv[1]).read()
b = bytes(int(x, 16) for x in re.findall(r'0x([0-9a-fA-F]{2})\b', t))
assert 4096 < len(b) < 32768 and b[510:512] == b"\x55\xaa", len(b)
open(sys.argv[2], "wb").write(b)
PYHDD
# ROOT_SLIM=1 (Justin's Dell, 07.10.2026): the root file system carries NO copy of the boot files. They are only
# there for the installer to copy onto another disk; a stick that is already installed does not need them. They
# are 8.8 MB of a 44 MB root, and the Dell stick's 96 MiB EFI partition cannot hold the old root, the new root and
# the kernel at once (tools: /root/abbilder/dell-update.py says "TIGHT DOES NOT FIT"). The slim root is 38 MiB. The
# installer entry of this image cannot install; use the normal image for that.
# r1223: BOOT_KERNEL_COPY=0 (default) leaves the 9.4 MB kernel copy /boot/osum.mb OUT of the root. The stick carries the
# kernel on its EFI partition and the installer mounts that partition to copy it (instkern.kern_quelle). Only a boot
# WITHOUT such a medium (QEMU -kernel/-initrd gates that run the installer) needs BOOT_KERNEL_COPY=1.
BOOTK=()
[ "${BOOT_KERNEL_COPY:-0}" = 1 ] && BOOTK=("/boot/osum.mb=$OUT/osum.mb")
BOOT_LOADER_EFI="$LIMINE/BOOTX64.EFI"
BOOTO=()
if [ "${OSBOOT:-1}" = 1 ]; then
    bash tools/bootloader/build.sh "$OUT/osboot.efi" > "$OUT/osboot-build.txt" 2>&1 || fehler "osboot build failed"
    python3 tools/bootloader/mklogo.py assets/brand/signet-1024.png "$OUT/osboot.logo" > /dev/null || fehler "osboot logo conversion failed"
    printf 'menu hidden\nkeywait 300\nlogo /osboot.logo\n' > "$OUT/osboot.cfg"
    BOOT_LOADER_EFI="$OUT/osboot.efi"
    bash tools/bootloader/build-bios.sh "$OUT/osboot-bios" > "$OUT/osboot-bios.log" 2>&1 \
        || { cat "$OUT/osboot-bios.log" >&2; fehler "osboot bios build failed"; }
    BOOTO=("/boot/osboot.cfg=$OUT/osboot.cfg" "/boot/osboot.logo=$OUT/osboot.logo" "/boot/limine.efi=$LIMINE/BOOTX64.EFI"
           "/boot/osboot-stage0.bin=$OUT/osboot-bios/osboot-stage0.bin"
           "/boot/osboot-stage2.bin=$OUT/osboot-bios/osboot-stage2.bin")
fi
if [ "${ROOT_SLIM:-0}" != 1 ]; then
ARGS+=(/boot/ "${BOOTK[@]}" "${BOOTO[@]}"
       "/boot/BOOTX64.EFI=$BOOT_LOADER_EFI"
       "/boot/limine-bios.sys=$LIMINE/limine-bios.sys"
       "/boot/limine-hdd.bin=$OUT/limine-hdd.bin")
fi
#
cat > "$OUT/inittab" <<'EOFTAB'
sh:konsole:ctrl:/bin/sh
hwinv:grafik:once:/bin/hwinv -d /var/jarvis/hwinv.txt
vaultd:grafik:respawn:/bin/vaultd
EOFTAB
[ "$IMAGE_PROFILE" = personal ] && printf 'fsgrow:grafik:once:/bin/ota system grow bg\n' >> "$OUT/inittab"
[ "$BBSH" = 1 ] && sed -i 's|^sh:konsole:ctrl:/bin/sh$|sh:konsole:ctrl:/bin/osh|' "$OUT/inittab"
printf 'grafik
' > "$OUT/ziel"
ARGS+=("/etc/inittab=$OUT/inittab" "/etc/ziel=$OUT/ziel")
ARGS+=("/bin/hwsnap=$ROOT/assets/scripts/hwsnap.sh@0755:0:0")
# ODB=1: DEBUG BUILD ONLY (docs/ODB.md). The debug agent odbd listens on COM2 (/dev/odb0), is started by init, and is
# enabled by /etc/odb.conf (enable=1). The shared secret is read from ODB_TOKEN_FILE (default /root/abbilder/odb.token,
# see `tools/vbox/run.sh odb-token`). The default release image has NO agent, no token, no inittab line.
if [ "${ODB:-0}" = 1 ]; then
    ODB_TOKEN_FILE=${ODB_TOKEN_FILE:-/root/abbilder/odb.token}
    [ -s "$ODB_TOKEN_FILE" ] || { echo "ODB=1: token file $ODB_TOKEN_FILE missing (tools/vbox/run.sh odb-token)" >&2; exit 1; }
    printf 'odbd:*:respawn:/bin/odbd\n' >> "$OUT/inittab"
    printf 'enable=1\n' > "$OUT/odb.conf"
    ARGS+=("/etc/odb.token=$ODB_TOKEN_FILE@0600:0:0" "/etc/odb.conf=$OUT/odb.conf@0644:0:0")
    echo "build.sh: ODB=1 -- debug agent odbd enabled (COM2), token from $ODB_TOKEN_FILE"
fi
DBGSRV_DEFAULT=0; [ "$IMAGE_PROFILE" = personal ] && DBGSRV_DEFAULT=1
if [ "${DBGSRV:-$DBGSRV_DEFAULT}" = 1 ]; then
    DBGSRV_TOKEN_FILE="${IMG%.img}.dbgsrv.token"
    ( umask 077; head -c 24 /dev/urandom | od -An -tx1 | tr -d ' \n' > "$DBGSRV_TOKEN_FILE" )
    printf 'dbgsrv:*:respawn:/bin/dbgsrv:netz,log=/var/log/dbgsrv.log\n' >> "$OUT/inittab"
    ARGS+=("/etc/dbgsrv.token=$DBGSRV_TOKEN_FILE@0600:0:0")
    echo "build.sh: DBGSRV=1 -- debug HTTP service dbgsrv on port 8765 (docs/DEBUG-NET.md), token in $DBGSRV_TOKEN_FILE"
fi
ARGS+=(/dev/ /proc/ /mnt/ /esp/ /tmp/ /store/ /apps/ /system/ /run/)
#
ARGS+=(/beispiel/ "/beispiel/hallo.fi=assets/beispiel/hallo.fi")
ARGS+=(/etc/ssl/ /etc/jarvis/ /var/ /var/log/ /var/jarvis/)
if [ "${HANGSLOT_PREBUILD:-1}" = 1 ]; then
    head -c 8192 /dev/zero > "$OUT/hangslot.zero"
    ARGS+=(/var/crash/ "/var/crash/hangslot=$OUT/hangslot.zero@0600:0:0")
fi
# AB-016: THE ACTION BUS (docs/ACTION-BUS.md). The broker /bin/orientbus
# and the settings provider /bin/settingsd are started by the session
# (kgui.desk_start, before the sign-in) -- there is no init on an image
# with a screen. What they read: the rules, the settings schema, and the
# wrapper directory with the settings manifest. The audit log goes to
# /var/log/orientbus.log, the settings journal next to it.
# 04.10.2026 (Justin, explicit): on his own personal stick Jarvis may read and
# press through the accessibility tree without a person at the keyboard for
# every call. Still dry-run first (dryfirst jarvis stays); the public image
# keeps the plain rules.
cp -f etc/orientbus/policy "$OUT/policy"
if [ "$IMAGE_PROFILE" = personal ]; then
    printf '\n# personal stick: Justin allowed Jarvis the accessibility tree (04.10.2026)\nallow jarvis a11y.* write\n' >> "$OUT/policy"
fi
ARGS+=(/etc/orientbus/ /etc/actions.d/
       "/etc/orientbus/policy=$OUT/policy"
       "/etc/settings.schema=etc/settings.schema"
       "/etc/actions.d/settings.actions=etc/actions.d/settings.actions"
       # A11Y-2 (AB-021): the accessibility tree on the bus, provider /bin/axd
       "/etc/actions.d/a11y.actions=etc/actions.d/a11y.actions"
       # DAILY-DRIVER (P-007): the program store -- provider /bin/stored, window /bin/store
       "/etc/actions.d/store.actions=etc/actions.d/store.actions"
       "/etc/actions.d/media.actions=etc/actions.d/media.actions"
       "/etc/actions.d/xfx.actions=etc/actions.d/xfx.actions"
       "/etc/store.conf=etc/store.conf")
cp -f "${HANDLERS_CONF:-etc/handlers.conf}" "$OUT/handlers.conf"
ARGS+=("/etc/handlers.conf=$OUT/handlers.conf@0644")
ARGS+=("/etc/hotkeys.conf=$OUT/hotkeys.conf@0644"
       "/etc/wmplug.conf=$OUT/wmplug.conf@0644"
       "/etc/wmplug.autostart=$OUT/wmplug.autostart@0644"
       "/etc/autostart.conf=$OUT/autostart.conf@0644"
       "/etc/apprights.conf=$OUT/apprights.conf@0644"
       "/etc/screenreader.conf=$OUT/screenreader.conf@0644"
       "/etc/actions.d/screenreader.actions=etc/actions.d/screenreader.actions")
# r145: THE SOCIAL LAYER on the shipped image (docs/SOCIAL.md). The programs /bin/social,
# /bin/soclocal, /bin/melder (PROGS) and /bin/socfleitec (APPS) are built above; here the
# data they read: the action manifest (read by orient-bus), the accounts (one provider
# line = one account) and the games list (empty, filled by `socfleitec games`). The
# session (kgui.desk_start) starts `social serve` + `melder serve` when /bin/social exists.
# The Fleitec account stays unpaired until `act call social.accounts.login provider=fleitec`.
printf 'provider local /bin/soclocal\nprovider fleitec /bin/socfleitec /etc/social/fleitec.conf\n' > "$OUT/social.providers"
printf 'url=https://chat.fleitec.com\n' > "$OUT/social.fleitec.conf"
: > "$OUT/social.games.tsv"
SOCIAL_SEED_ARGS=()
if [ -n "${SOCIAL_SEED:-}" ]; then
    [ -f "$SOCIAL_SEED/games.tsv" ] && cp "$SOCIAL_SEED/games.tsv" "$OUT/social.games.tsv"
    for seed_file in local.book local.invites apps; do
        [ -f "$SOCIAL_SEED/$seed_file" ] && SOCIAL_SEED_ARGS+=("/etc/social/$seed_file=$SOCIAL_SEED/$seed_file@0644")
    done
fi
ARGS+=(/etc/social/ /apps/social.prog/
       "/apps/social.prog/ACTIONS=pakete/social/ACTIONS@0644"
       "/apps/social.prog/SETTINGS=pakete/social/SETTINGS@0644"
       "/etc/social/providers=$OUT/social.providers@0644"
       "/etc/social/fleitec.conf=$OUT/social.fleitec.conf@0644"
       "/etc/social/games.tsv=$OUT/social.games.tsv@0644")
[ "${#SOCIAL_SEED_ARGS[@]}" -gt 0 ] && ARGS+=("${SOCIAL_SEED_ARGS[@]}")
if [ -n "$ROOTS" ] && [ -s "$ROOTS" ]; then
    ARGS+=("/etc/ssl/roots.pem=$ROOTS")
    # OpenSSL (python ssl) looks at /etc/ssl/cert.pem by default; curl+mbedtls is built for /etc/ssl/roots.pem
    ARGS+=("/etc/ssl/cert.pem@/etc/ssl/roots.pem")
fi
# ================================ RUNDE MERGE9: DIE GROSSEN MITBRINGSEL
#
#   BUSYBOX=...  LUA=...  SQLITE=...
#
for mit in "BUSYBOX:/bin/busybox" \
           "LUA:/bin/lua" "SQLITE:/bin/sqlite3"; do
    mvar=${mit%%:*}; mziel=${mit##*:}
    mpfad=$(eval "printf '%s' \"\${$mvar:-}\"")
    if [ -n "$mpfad" ] && [ -s "$mpfad" ]; then
        ARGS+=("$mziel=$mpfad")
        gebaut="$gebaut ${mziel##*/}"
        sagen "mitbringsel $(stat -c%s "$mpfad") Oktette  $mziel aus $mpfad"
    elif [ -n "$mpfad" ]; then
        echo "== NOTE: $mvar=$mpfad is empty or missing -- $mziel is left out" >&2
    fi
done
# PROOF STONES (optional): STONES=<dir> from tools/unterbau/build-stones.sh (python3, lib/python312.zip, lib/os.pyc, lib/ext/*.so, curl, git).
# python3 lives in /usr/bin and its stdlib in /usr/lib: getpath walks up from the executable dir and never tests "/" when the binary sits
# directly in /bin, so a plain /bin/python3 would not find its prefix (r698). /bin/python3 is a SYMLINK to /usr/bin/python3 (getpath resolves it).
if [ -n "${STONES:-}" ] && [ -r "$STONES/python3" ]; then
    ARGS+=(/usr/ /usr/bin/ /usr/lib/ /usr/lib/python3.12/ /usr/lib/python3.12/lib-dynload/
           "/usr/bin/python3=$STONES/python3" "/usr/lib/python312.zip=$STONES/lib/python312.zip"
           "/usr/lib/python3.12/os.pyc=$STONES/lib/os.pyc" "/bin/python3->/usr/bin/python3")
    for so in "$STONES"/lib/ext/*.so; do
        [ -e "$so" ] && ARGS+=("/usr/lib/python3.12/lib-dynload/$(basename "$so")=$so")
    done
    sagen "stein        python3 nach /usr/bin, Stdlib /usr/lib, /bin/python3 -> /usr/bin/python3"
fi
if [ -n "${STONES:-}" ]; then
    [ -r "$STONES/curl" ] && ARGS+=("/bin/curl=$STONES/curl")
    [ -r "$STONES/git" ] && ARGS+=("/bin/git=$STONES/git" /share/ /share/git-core/ /share/git-core/templates/)
    # shellcheck disable=SC2207
    ARGS+=($(devstones_spec "$STONES"))
    sagen "stein        curl git (+https helpers) make tcc aus $STONES"
fi
# WLAN-8265 (HP EliteBook): bundle Intel's firmware on the PRIVATE stick only. The blob is never in git: it is taken from a
# cache file (WLAN_FW_FILE, default /root/fw-cache/iwlwifi-8265-36.ucode), checked against its SHA-256 pin, and copied unmodified to
# /lib/firmware/intel/iwlwifi/ together with Intel's licence text (docs/WLAN-8265.md section 3). Not bundled when IMAGE_PROFILE=public.
WLAN_FW_FILE=${WLAN_FW_FILE:-/root/fw-cache/iwlwifi-8265-36.ucode}
WLAN_FW_PIN=1336afcd028ed094d1fe33893c84c273bb5711be52970040344a75a12f276d56
WLAN_FW_LIC=${WLAN_FW_LIC:-/root/fw-cache/LICENCE.iwlwifi_firmware}
if [ "${IMAGE_PROFILE:-}" != public ] && [ -r "$WLAN_FW_FILE" ] && [ "$(sha256sum "$WLAN_FW_FILE" | cut -d' ' -f1)" = "$WLAN_FW_PIN" ]; then
    ARGS+=(/lib/firmware/ /lib/firmware/intel/ /lib/firmware/intel/iwlwifi/ "/lib/firmware/intel/iwlwifi/iwlwifi-8265-36.ucode=$WLAN_FW_FILE")
    [ -r "$WLAN_FW_LIC" ] && ARGS+=("/lib/firmware/intel/iwlwifi/LICENCE.iwlwifi_firmware=$WLAN_FW_LIC")
    sagen "wlan fw     iwlwifi-8265-36.ucode (pinned) nach /lib/firmware/intel/iwlwifi/"
else
    sagen "wlan fw     nicht gebuendelt (Datei oder SHA-Pin fehlt, oder IMAGE_PROFILE=public)"
fi
# WLAN_CONF=<file>: "ssid <name>" / "psk <password>" lines -> /etc/wlan.conf (private stick; same format as `wlan verbinden`).
if [ "${IMAGE_PROFILE:-}" != public ] && [ -n "${WLAN_CONF:-}" ] && [ -s "$WLAN_CONF" ]; then
    ARGS+=("/etc/wlan.conf=$WLAN_CONF")
    sagen "wlan.conf   aus $WLAN_CONF"
fi
ARGS+=("/etc/ota.conf=$OUT/ota.conf")
# DAILY-DRIVER: THE ZONE AND THE NETWORK CLOCK. `sntp boot` (started by
# the desktop) applies /etc/time.conf to the kernel and, with auto=true,
# sets the clock from /etc/ntp.conf as soon as the network is there. The
# personal image is Vienna (60 minutes + EU summer time) with the network
# clock on; the public image is UTC with it OFF -- a download that asks a
# server by itself on first start is the thing the public image avoids.
if [ "$IMAGE_PROFILE" = public ]; then
    printf 'offset=0\nrule=none\n' > "$OUT/time.conf"
    NTPAUTO=false
else
    printf 'offset=60\nrule=eu\n' > "$OUT/time.conf"
    NTPAUTO=true
fi
printf '# /etc/ntp.conf -- the network clock (sntp boot)\n# server  hosts or host:port, comma separated; minsources  servers that must agree; auto  true/false; abstand  seconds between two checks\nserver=0.pool.ntp.org,1.pool.ntp.org,2.pool.ntp.org,3.pool.ntp.org\nminsources=2\nauto=%s\nabstand=43200\n' "$NTPAUTO" > "$OUT/ntp.conf"
ARGS+=("/etc/time.conf=$OUT/time.conf" "/etc/ntp.conf=$OUT/ntp.conf")
# SETBROKER2 (r1279): the pointer and power settings. Both files belong to root and exist from the first
# boot with the built-in defaults (no change in behaviour); the signed-in person cannot write them, the
# settings window changes them through /bin/settingsd (settings.set mouse.* / power.*), which runs as root.
printf '# /etc/mouse.conf -- written by settingsd (keys mouse.*)\nspeed=100\naccel=0\nnatural=false\ngestures=true\n' > "$OUT/mouse.conf"
# W-TPSET2: touchpad defaults like Windows 11 (tap on, two-finger tap = right click, tap-and-drag on, corner off,
# "down motion scrolls down", momentum on, pinch on, three/four finger swipe = apps + desktop). settingsd rewrites it.
printf '# /etc/touchpad.conf -- written by settingsd (keys touchpad.*)\ntap=true\ntap2=true\ndrag=true\ncorner=true\nnatural=false\nscrollspeed=100\nmomentum=true\npinch=true\nscroll=true\nswipe3=1\nswipe4=1\ntyping=true\nenabled=true\n' > "$OUT/touchpad.conf"
printf '# /etc/power.conf -- written by settingsd (keys power.*), read by powerd\nlid_bat=sleep\nlid_ac=sleep\nscreen_bat=300\nscreen_ac=600\nstandby_bat=900\nstandby_ac=0\nprofile_bat=save\nprofile_ac=balanced\n' > "$OUT/power.conf"
ARGS+=("/etc/mouse.conf=$OUT/mouse.conf" "/etc/touchpad.conf=$OUT/touchpad.conf" "/etc/power.conf=$OUT/power.conf")
# REMOTE INPUT (click/type through the bridge) MUST NEVER BE ON IN A PUBLIC
# IMAGE: refuse the build if the permissions file says `input = yes` there.
if [ "$IMAGE_PROFILE" = public ] && grep -Eq '^[[:space:]]*input[[:space:]]*=[[:space:]]*yes' "$OUT/permissions.conf"; then
    fehler "input = yes gehoert nicht in das oeffentliche Abbild"
fi
if [ "$IMAGE_PROFILE" = public ] && grep -Eq '^[[:space:]]*(devmode[[:space:]]*=[[:space:]]*yes|screenshot[[:space:]]*=[[:space:]]*always)' "$OUT/permissions.conf"; then
    fehler "devmode = yes / screenshot = always does not belong in the public image"
fi
sagen "fernsteuerung (input) $(grep -Eq '^[[:space:]]*input[[:space:]]*=[[:space:]]*yes' "$OUT/permissions.conf" && echo ja || echo nein)"
ARGS+=("/etc/jarvis/permissions.conf=$OUT/permissions.conf")
# PRE-PAIRED DEVICE KEY (personal image only). The seed was generated on
# the JARVIS server and its public key is already registered there
# (bridge /bridge/pair what=preauth), so the helper signs in right
# after boot -- nobody has to type `jarvisctl pair <code>` at the
# machine. Mode 600: jsig refuses a key others can read.
if [ -n "${JARVIS_DEVICE_KEY:-}" ]; then
    [ -s "$JARVIS_DEVICE_KEY" ] || fehler "JARVIS_DEVICE_KEY=$JARVIS_DEVICE_KEY fehlt"
    ARGS+=("/etc/jarvis/device.key=$JARVIS_DEVICE_KEY@600")
    sagen "device.key  vorab gekoppelt ($(cut -c1-8 "${JARVIS_DEVICE_KEY%.key}.pub" 2>/dev/null)...)"
fi
ARGS+=("/system/SCHLUESSELGEN=$OUT/SCHLUESSELGEN")
ARGS+=("/system/FASSUNG=$OUT/FASSUNG")
ARGS+=("/system/SYSVERSION=$OUT/SYSVERSION")
ARGS+=("/etc/osversion=$OUT/osversion")
# /system/BUILD: which tree this image came from (commit, "+" when the
# tree had uncommitted changes, build time UTC). Read remotely with
# `cat /system/BUILD` -- the only way to tell two builds apart from a
# distance, `uname` says the same for all of them.
{ printf '%s' "$(git rev-parse --short=8 HEAD 2>/dev/null || echo unknown)"
  git diff --quiet HEAD -- kernel lib tools assets 2>/dev/null || printf '+'
  printf ' %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"; } > "$OUT/BUILD"
ARGS+=("/system/BUILD=$OUT/BUILD")
ARGS+=(/system/factory/)
for factory_ in mouse touchpad power time ntp sperre taskbar theme; do
    [ -f "$OUT/$factory_.conf" ] && ARGS+=("/system/factory/$factory_.conf=$OUT/$factory_.conf@0644")
done
if [ -n "$KEY" ] && [ -s "$KEY" ]; then
    ARGS+=("/system/schluessel.pub=$KEY")
    sagen "schluessel  $(stat -c%s "$KEY") Oktette aus $KEY"
else
    sagen "schluessel  KEINER -- ota nimmt kein Verzeichnis an"
fi
if [ -n "${OTA_ERSATZ:-}" ] && [ -s "${OTA_ERSATZ}" ]; then
    ARGS+=("/system/ersatz.pub=$OTA_ERSATZ")
fi
# The Terminal bundle starts /bin/term on this image: a NEW window with
# its own tty per start (kernel SYS_OSUM_TERMNEW). The source tree keeps
# /bin/sh in start.txt because the smaller test images do not build term.
TERM_START=/bin/sh
case " $PROGS " in *" term "*) TERM_START=/bin/term ;; esac
while read -r z; do
    [ "$z" = "/apps/terminal.osp/start@/bin/sh" ] && z="/apps/terminal.osp/start@$TERM_START"
    ARGS+=("$z")
done < <(python3 tools/k15/bundle.py "$RENDERED/assets/apps" "$OUT/buendel" nur="$PROGS")
while read -r z; do ARGS+=("$z"); done < "$OUT/baum/liste"
if [ -s "${XR_DIR:-/root/jarvis/data/orientos-xremote/system}/freeviewer-host" ]; then
    XR_ROOT="$OUT/xremote-root"
    bash tools/xremote/stage.sh "$XR_ROOT" > /dev/null || fehler "xremote stage failed"
    while read -r z; do ARGS+=("$z"); done < <(python3 tools/xremote/mkfsargs.py "$XR_ROOT")
    PFLICHT_XREMOTE="/apps/xremote.osp/INFO /apps/xremote.osp/INITTAB /apps/xremote.osp/DEFAULTS /apps/xremote.osp/start /apps/xremote.osp/bin/freeviewer-host /apps/xremote.osp/bin/xremoted /apps/xremote.osp/bin/xremote /apps/xremote.osp/lib/ld-musl-x86_64.so.1 /apps/xremote.osp/lib/libgcc_s.so.1 /system/AKTUELL"
fi
# W-IMG2 (r921): JARVIS Mini + the global hotkey helper. Personal stick only (the box needs the chat server).
#   /bin/hotkeyd   started by the desktop autostart line `hotkey` (only when /etc/hotkeys.conf exists)
#   /bin/jarvismini  started hidden at login by the autostart line `jmini` (/etc/wmplug.conf: prog=/bin/jarvismini);
#                    --as-app labels it app:jarvismini and drops to uid 1000, so /etc/apprights.conf is REALLY checked
#   Ctrl+Alt+J -> hotkeyd -> bus action jarvismini.toggle -> the box shows / hides
{ cat etc/wmplug.conf; printf 'screenreader rights=0x001 prog=/bin/screenreader\n'; } > "$OUT/wmplug.conf"
printf 'hotkey\nscreenreader serve\n' > "$OUT/wmplug.autostart"
: > "$OUT/autostart.conf"
printf 'ctrl+alt+n screenreader.toggle\n' > "$OUT/hotkeys.conf"
printf 'screenreader hotkey\n' > "$OUT/apprights.conf"
printf 'autostart=0\nenabled=0\n' > "$OUT/screenreader.conf"
if [ "$IMAGE_PROFILE" = personal ]; then
    # W-MINI2: link mode (no "ip port" line): the Mini talks to /bin/jmlink, which reaches the real server over TLS
    printf 'server jarvis.fleitec.com\n' > "$OUT/jarvismini.conf"
    printf 'jarvismini window.float,hotkey,net\n' >> "$OUT/apprights.conf"
    printf '\n# W-IMG2: JARVIS Mini, started hidden at login (not a plugin: only the name -> prog= mapping is used)\n' >> "$OUT/wmplug.conf"
    printf 'jmini rights=0x001 prog=/bin/jarvismini\n' >> "$OUT/wmplug.conf"
    JM_AUTOSTART='jmini --hidden --as-app'
    [ "${HP_STICK:-0}" = 1 ] && [ "${JM_HIDDEN:-0}" != 1 ] && JM_AUTOSTART='jmini --as-app'
    printf '%s\n' "$JM_AUTOSTART" >> "$OUT/wmplug.autostart"
    { cat etc/hotkeys.conf; cat "$OUT/hotkeys.conf"; } > "$OUT/hotkeys.all" && mv "$OUT/hotkeys.all" "$OUT/hotkeys.conf"
    ARGS+=("/etc/jarvismini.conf=$OUT/jarvismini.conf@0644"
           "/etc/actions.d/jarvismini.actions=etc/actions.d/jarvismini.actions@0644"
           /apps/jarvismini.osp/
           "/apps/jarvismini.osp/INFO=pakete/jarvismini/INFO@0644"
           "/apps/jarvismini.osp/start@/bin/jarvismini")
    if [ "${HP_STICK:-0}" = 1 ]; then
        printf 'on\n' > "$OUT/jarvismini.debug"
        ARGS+=("/etc/jarvismini.debug=$OUT/jarvismini.debug@0644")
    fi
fi
# LCSH: extra mkfs specs for gates (`<path>=<host file>` words, no blanks inside) -- e.g. tools/usbimg/bbsh.sh puts a musl test program on the stick
# shellcheck disable=SC2206
[ -n "${USBIMG_EXTRA:-}" ] && ARGS+=($USBIMG_EXTRA)
if [ -n "${USBIMG_SPECFILE:-}" ]; then
    mapfile -t SPEC_LINES < "$USBIMG_SPECFILE"
    ARGS+=("${SPEC_LINES[@]}")
fi
ph licenses
printf '%s\n' "${ARGS[@]:3}" > "$OUT/licenses.in"
python3 -I tools/licenses/notices.py image "$IMAGE_PROFILE" "$OUT/licenses" "$OUT/licenses.in" \
    || fehler "image contains a file without a licence entry (licenses/registry.txt)"
mapfile -t LICENSE_SPECS < "$OUT/licenses/specs.txt"
ARGS+=("${LICENSE_SPECS[@]}")
ph pre-mkfs
if [ -z "${FS_BLOCKS_SET:-}" ] && [ "${ROOT_SLIM:-0}" != 1 ] && [ "${FS_AUTO:-1}" = 1 ]; then
    ARGS[2]=$(python3 -I tools/usbimg/fssize.py "${FS_FREE_MIB:-6}" "$FS_INODES" "${ARGS[@]:3}")
fi
mkfs_try=0
while :; do
    bash tools/mkfsfi/mkfs.sh "${ARGS[@]}" > "$OUT/mkfs.log" 2>&1 && break
    mkfs_try=$(( mkfs_try + 1 ))
    if [ -z "${FS_BLOCKS_SET:-}" ] && [ "$mkfs_try" -lt 4 ] && grep -q "disk is full" "$OUT/mkfs.log"; then
        ARGS[2]=$(( ARGS[2] + ARGS[2] / 5 + 2048 ))
        continue
    fi
    tail -20 "$OUT/mkfs.log" >&2; fehler "mkfs.py fehlgeschlagen"
done
sagen "wurzel      $(stat -c%s "$OUT/root.img") Oktette OFS v3"

# ============================================== 5. COUNT, DO NOT HOPE
PFLICHT="/usr/share/locale/de/messages /usr/share/locale/en/messages /usr/share/licenses/THIRD-PARTY-NOTICES \
/lib/sans.ttf /lib/mono.ttf /lib/icons.ttf /lib/bold.ttf /users/root/config/locale \
/etc/netview/state-online /etc/netview/state-nocarrier \
/etc/netview/state-noip /etc/netview/state-noroute \
/etc/netview/mark-filtered /etc/netview/mark-faked /etc/netview/mark-none \
/etc/netview/sys-faking /etc/netview/tile-fake /etc/netview/tile-net \
/etc/netview/tile-hide /etc/netview/tile-dark \
/etc/netview/tile-power /etc/netview/tile-tile /etc/taskbar.conf /etc/netlauf.sh \
/etc/module.conf \
/etc/theme.conf /etc/shapes/osum /etc/shapes/classic \
/etc/schemas/day /etc/schemas/night /etc/themes/tageslicht \
/bin/desktop /bin/taskbar /bin/netview /bin/explorer /boot/osum.mb \
/bin/ota /bin/fetch /bin/host /bin/dhcp /bin/netd /bin/log /bin/jarvisd /bin/jsig /bin/ipprint /bin/printd \
/bin/jarvisctl /bin/pollbr /etc/ota.conf /etc/jarvis/permissions.conf \
/system/FASSUNG /system/SCHLUESSELGEN \
/apps/explorer.osp/start /apps/editor.osp/start /apps/terminal.osp/start \
/bin/nedit /apps/editor.osp/INFO \
/bin/trashbin /apps/trashbin.osp/start /apps/trashbin.osp/INFO \
/usr/share/appreg/trashbin/symbol /etc/trash.conf \
/usr/share/appreg/top/symbol /usr/share/appreg/top/console /usr/share/appreg/edit/alias /apps/launcher.osp/start /apps/settings.osp/start \
/apps/settings.osp/INFO /usr/share/appreg/settings/symbol \
/bin/taskmgr /apps/taskmgr.osp/start /apps/taskmgr.osp/INFO \
/usr/share/appreg/taskmgr/symbol \
/bin/shutdown /bin/power /bin/firnc /bin/fas /beispiel/hallo.fi \
/bin/installer /apps/installer.osp/start /apps/installer.osp/INFO \
/usr/share/appreg/installer/symbol \
/bin/init /etc/inittab /etc/ziel \
/bin/orientbus /bin/act /bin/settingsd /etc/orientbus/policy \
/etc/settings.schema /etc/actions.d/settings.actions \
/bin/axd /etc/actions.d/a11y.actions /etc/actions.d/screenreader.actions /etc/screenreader.conf \
/bin/pdfview /apps/pdfview.osp/start /apps/pdfview.osp/INFO /usr/share/appreg/pdfview/symbol \
/bin/open /etc/handlers.conf \
/bin/store /bin/stored /bin/mediad /etc/actions.d/store.actions /etc/actions.d/media.actions /etc/store.conf \
/apps/store.osp/start /apps/store.osp/INFO /usr/share/appreg/store/symbol \
/bin/social /bin/soclocal /bin/melder /bin/freunde /bin/partyrun /bin/socfleitec /apps/social.prog/ACTIONS /apps/social.prog/SETTINGS /etc/social/providers /etc/social/fleitec.conf /etc/social/games.tsv /bin/sysinfo /bin/hwinv /bin/privacy /bin/welcome /bin/elevate /bin/msgbox /apps/welcome.osp/start /apps/welcome.osp/INFO /bin/runbox /apps/run.osp/start /apps/run.osp/INFO /usr/share/appreg/run/symbol /bin/osk /apps/osk.osp/start /apps/osk.osp/INFO /usr/share/appreg/osk/symbol /bin/charmap /apps/charmap.osp/start /apps/charmap.osp/INFO /usr/share/appreg/charmap/symbol /bin/devmgr /apps/devmgr.osp/start /apps/devmgr.osp/INFO /usr/share/appreg/devmgr/symbol /bin/vplay /apps/vplay.osp/start /apps/vplay.osp/INFO /usr/share/appreg/vplay/symbol /bin/xclip /bin/cliphist /apps/cliphist.osp/start /apps/cliphist.osp/INFO /usr/share/appreg/cliphist/symbol \
/users/$KONTO/ /users/$KONTO/config/"
[ -f "$OUT/autologin" ] && PFLICHT="$PFLICHT /etc/autologin"
PFLICHT="$PFLICHT ${PFLICHT_XREMOTE:-} /bin/dialogd /bin/vaultd /bin/vaultctl /bin/vaultprompt /bin/vaultui /apps/vault.osp/start /apps/vault.osp/INFO /usr/share/appreg/vault/symbol /bin/wlanpersist /bin/wmplug /bin/hotkeyd /etc/wmplug.conf /etc/wmplug.autostart /etc/hotkeys.conf /etc/apprights.conf /bin/apprights"
[ "$IMAGE_PROFILE" = personal ] && PFLICHT="$PFLICHT /bin/bench /apps/widgets.osp/start"
[ "$IMAGE_PROFILE" = personal ] && PFLICHT="$PFLICHT /bin/jarvismini /apps/jarvismini.osp/start /apps/jarvismini.osp/INFO /etc/jarvismini.conf /etc/actions.d/jarvismini.actions /bin/jmlink /bin/snip /bin/snipt"
[ "${ROOT_SLIM:-0}" = 1 ] || [ "${BOOT_KERNEL_COPY:-0}" != 1 ] && PFLICHT=${PFLICHT//\/boot\/osum.mb/}
bash tools/mkfsfi/mkfs.sh list "$OUT/root.img" > "$OUT/liste.txt" 2>&1 \
    || fehler "das fertige Dateisystem laesst sich nicht lesen"
fehlt=0
for f in $PFLICHT; do
    grep -qE "(^|[[:space:]])${f}([[:space:]]|\$)" "$OUT/liste.txt" || {
        echo "== MISSING IN THE IMAGE: $f" >&2; fehlt=$((fehlt + 1)); }
done
[ "$fehlt" = 0 ] || fehler "$fehlt Pflichtdatei(en) fehlen im Abbild"
sagen "geprueft    $(echo $PFLICHT | wc -w) Pflichtpfade im fertigen Dateisystem"
# ROUND LIVE: THE PUBLIC IMAGE IS CHECKED, NOT TRUSTED. Read back from
# the finished file system: /etc/passwd, /etc/shadow and /etc/group may
# name root and the live user and nobody else, /users/ may hold nothing
# else, and the bridge settings must be the factory ones (no server=).
if [ "$IMAGE_PROFILE" = public ]; then
    python3 tools/usbimg/pubcheck.py "$OUT/root.img" "$KONTO" \
        || fehler "das oeffentliche Abbild enthaelt Persoenliches -- abgebrochen"
    sagen "oeffentlich geprueft: nur root (gesperrt) und $KONTO, Bruecke aus"
fi

UML=$(python3 -c '
import sys
d = open(sys.argv[1], "rb").read()
print(sum(d.count(c.encode("utf-8")) for c in "äöüßÄÖÜ"))
' "$OUT/root.img")
if [ "${UML:-0}" -lt 1 ]; then
    fehler "im Abbild steht kein einziger UTF-8-Umlaut"
fi
sagen "umlaute     $UML UTF-8-Umlautfolgen im fertigen Wurzelabbild"

# ================================================== 6. limine.conf
#
# THE MENU ON THE STICK CARRIES NO COMMENTS (24.09.2026). Limine shows
# the whole file in its editor (key E), and the development notes that
# stood here appeared under every entry -- in German, with notes about
# single machines. The reasons for every entry are in docs/STICK-MENUE.md
# now; this file only says WHAT is built. The build refuses a limine.conf
# with a comment line in it (see below).
#
# Titles are English and short. The desktop language still follows the
# system setting (/users/root/config/locale); only "(English)" forces it.
#
#   1  OrientOS                   the desktop, network, login
#   2  OrientOS (safe graphics)   no display settings, no audio, cache
#                                 flushed after every frame (fbflush)
#   3  OrientOS (no network)      the fallback: no nic, no dhcp, no jarvis
#   4  Command line               a shell with network, no graphics
#   5  Hardware diagnostics       report and stop, touches nothing
#   Advanced/                     the test and measuring entries; the
#                                 measuring board (tafel, herz) is only here
#
# The quoted heredoc stays quoted and the product name comes in through
# the placeholder, for the reason given in docs/STICK-MENUE.md.
cat > "$OUT/limine.conf" <<'EOF'
timeout: 5
default_entry: 1
verbose: yes
interface_branding: @BRAND_PRODUCT@ - Secure Boot must be OFF

/@BRAND_PRODUCT@
    protocol: multiboot1
    path: boot():/osum.mb
    module_path: boot():/root.img
    cmdline: modfs osum fastboot gfx disp audio wm wig desk wmshell nobootterm wmdauer crashhalt nopuls tz=60 tzrule=eu usb hidgen onehc apspin nic jarvis nosched noproc nofs anmeldung

/@BRAND_PRODUCT@ (safe graphics)
    protocol: multiboot1
    path: boot():/osum.mb
    module_path: boot():/root.img
    cmdline: modfs osum gfx fbflush wm wig desk wmshell nobootterm wmdauer crashhalt nopuls tz=60 tzrule=eu usb hidgen onehc apspin nic jarvis nosched noproc nofs anmeldung

/@BRAND_PRODUCT@ (no network)
    protocol: multiboot1
    path: boot():/osum.mb
    module_path: boot():/root.img
    cmdline: modfs osum gfx disp audio wm wig desk wmshell nobootterm wmdauer crashhalt nopuls tz=60 tzrule=eu usb hidgen onehc apspin nosched noproc nofs anmeldung

/@BRAND_PRODUCT@ (safe mode)
    protocol: multiboot1
    path: boot():/osum.mb
    module_path: boot():/root.img
    cmdline: modfs osum gfx wm wig desk wmshell nobootterm wmdauer crashhalt nopuls tz=60 tzrule=eu usb hidgen onehc apspin safe nosched noproc nofs anmeldung

/Command line
    protocol: multiboot1
    path: boot():/osum.mb
    module_path: boot():/root.img
    cmdline: modfs osum vfs usb hidgen onehc apspin nic console=ttyS0 nosched noproc nofs initsh

/Hardware diagnostics
    protocol: multiboot1
    path: boot():/osum.mb
    module_path: boot():/root.img
    cmdline: hwdiag hwdiagstop gfx nokbd nosched noproc nofs noring3

/Advanced

//@BRAND_PRODUCT@ (English)
    protocol: multiboot1
    path: boot():/osum.mb
    module_path: boot():/root.img
    cmdline: modfs osum gfx disp audio wm wig desk wmshell nobootterm wmdauer crashhalt nopuls tz=60 tzrule=eu usb hidgen onehc apspin nic jarvis nosched noproc nofs lang=en anmeldung

//@BRAND_PRODUCT@ (measuring board)
    protocol: multiboot1
    path: boot():/osum.mb
    module_path: boot():/root.img
    cmdline: modfs osum gfx disp audio wm wig desk wmshell wmdauer crashhalt nopuls tz=60 tzrule=eu usb hidgen onehc apspin tafel herz nic jarvis nosched noproc nofs anmeldung

//@BRAND_PRODUCT@ (network: interrupt pin)
    protocol: multiboot1
    path: boot():/osum.mb
    module_path: boot():/root.img
    cmdline: modfs osum gfx disp audio wm wig desk wmshell wmdauer crashhalt nopuls tz=60 tzrule=eu usb hidgen onehc apspin tafel herz nic nicintx dhcp jarvis nosched noproc nofs anmeldung

//@BRAND_PRODUCT@ (network: polled)
    protocol: multiboot1
    path: boot():/osum.mb
    module_path: boot():/root.img
    cmdline: modfs osum gfx disp audio wm wig desk wmshell wmdauer crashhalt nopuls tz=60 tzrule=eu usb hidgen onehc apspin tafel herz nic nicnoirq dhcp jarvis nosched noproc nofs anmeldung

//@BRAND_PRODUCT@ (framebuffer uncached)
    protocol: multiboot1
    path: boot():/osum.mb
    module_path: boot():/root.img
    cmdline: modfs osum gfx fbuc wm wig desk wmshell wmdauer tafel herz crashhalt nopuls tz=60 tzrule=eu usb hidgen onehc apspin nic nosched noproc nofs

//@BRAND_PRODUCT@ (framebuffer write-back)
    protocol: multiboot1
    path: boot():/osum.mb
    module_path: boot():/root.img
    cmdline: modfs osum gfx fbwb wm wig desk wmshell wmdauer tafel herz crashhalt nopuls tz=60 tzrule=eu usb hidgen onehc apspin nic nosched noproc nofs

//@BRAND_PRODUCT@ (status lamp, blink fields)
    protocol: multiboot1
    path: boot():/osum.mb
    module_path: boot():/root.img
    cmdline: modfs osum gfx wm wig desk wmshell wmdauer tafel herz pulsled crashhalt tz=60 tzrule=eu usb hidgen onehc apspin nic nosched noproc nofs

//@BRAND_PRODUCT@ (apps on core 0 only)
    protocol: multiboot1
    path: boot():/osum.mb
    module_path: boot():/root.img
    cmdline: modfs osum r3eins gfx wm wig desk wmshell wmdauer tafel herz crashhalt nopuls tz=60 tzrule=eu usb hidgen onehc apspin nic jarvis nosched noproc nofs

//@BRAND_PRODUCT@ (check: wrong GS base)
    protocol: multiboot1
    path: boot():/osum.mb
    module_path: boot():/root.img
    cmdline: modfs osum r3alle gsluege gfx wm wig desk wmshell wmdauer tafel herz crashhalt nopuls tz=60 tzrule=eu usb hidgen onehc apspin nic nosched noproc nofs

//@BRAND_PRODUCT@ (2560x1440)
    protocol: multiboot1
    path: boot():/osum.mb
    module_path: boot():/root.img
    resolution: 2560x1440
    cmdline: modfs osum gfx wm wig desk wmshell wmdauer usb hidgen onehc apspin nosched noproc nofs

//@BRAND_PRODUCT@ (3840x2160)
    protocol: multiboot1
    path: boot():/osum.mb
    module_path: boot():/root.img
    resolution: 3840x2160
    cmdline: modfs osum gfx wm wig desk wmshell wmdauer usb hidgen onehc apspin nosched noproc nofs

//Diagnostics, then desktop
    protocol: multiboot1
    path: boot():/osum.mb
    module_path: boot():/root.img
    cmdline: hwdiag modfs osum gfx wm wig desk wmshell wmdauer tafel herz usb hidgen nosched noproc nofs

//USB diagnostics
    protocol: multiboot1
    path: boot():/osum.mb
    module_path: boot():/root.img
    cmdline: hwdiag usb hidgen usbleg usbstop gfx nokbd nosched noproc nofs noring3

//Network self-test (no keyboard)
    protocol: multiboot1
    path: boot():/osum.mb
    module_path: boot():/root.img
    cmdline: modfs osum vfs netlauf usb hidgen onehc apspin nic console=ttyS0 nosched noproc nofs initsh

//Vector unit check
    protocol: multiboot1
    path: boot():/osum.mb
    module_path: boot():/root.img
    cmdline: hwdiag hwdiagstop vecproc gfx nokbd nosched noproc nofs noring3

//Graphics survey
    protocol: multiboot1
    path: boot():/osum.mb
    module_path: boot():/root.img
    cmdline: hwdiag hwdiagstop grafik gfx nokbd nosched noproc nofs noring3
EOF

if [ "${LIVE_ROOT:-0}" = 1 ]; then
    sed -i '0,/cmdline: modfs osum fastboot/ s/ nofs anmeldung$/ nofs anmeldung nowdt/' "$OUT/limine.conf"
fi
sed -i "s|@BRAND_PRODUCT@|$BRAND_PRODUCT|g" "$OUT/limine.conf" \
    || fehler "der Produktname liess sich nicht in limine.conf einsetzen"
if grep -q '@BRAND_PRODUCT@' "$OUT/limine.conf"; then
    fehler "in limine.conf steht noch ein Platzhalter"
fi
# PERSONAL STICK (27.09.2026, Dell 9020 as an unattended test device).
# Entry 1 is the boot the Dell ran all night without a single panic: no
# `vfs`, no AHCI bring-up -- plus `crashrestart`, so a kernel panic
# resets the box after 20 s instead of leaving it dead until somebody
# presses the button. The image with `vfs` + AHCI at boot in entry 1
# panicked in two of four starts on the Dell.
# Entry 2 (new) is the installer boot: `vfs` for /dev and `sata` for the
# AHCI disk (/dev/sda), also with `crashrestart`.
if [ "$IMAGE_PROFILE" = personal ]; then
    python3 - "$OUT/limine.conf" "$BRAND_PRODUCT" <<'PYVFS' || fehler "the personal boot menu could not be written"
import sys
path, prod = sys.argv[1], sys.argv[2]
lines = open(path).read().split('\n')
i = lines.index('/' + prod)
j = i + 1
while j < len(lines) and lines[j].startswith(' '):
    if lines[j].strip().startswith('cmdline:') and ' crashrestart' not in lines[j]:
        lines[j] = lines[j] + ' crashrestart'
    if lines[j].strip().startswith('cmdline:') and ' safeauto' not in lines[j]:
        lines[j] = lines[j] + ' safeauto'
    # r343: /dev in entry 1 too (installer from the desktop); the SATA disk
    # comes up on demand through the installer's own syscall, not at boot.
    if lines[j].strip().startswith('cmdline:') and ' vfs ' not in lines[j] + ' ':
        lines[j] = lines[j].replace('modfs osum ', 'modfs osum vfs ', 1)
    j += 1
body = lines[i + 1:j]
inst = ['', '/%s (install to SATA disk)' % prod]
for l in body:
    if l.strip().startswith('cmdline:'):
        if ' vfs ' not in l + ' ':
            l = l.replace('modfs osum ', 'modfs osum vfs ', 1)
        l = l + ' sata'
    inst.append(l)
lines[j:j] = inst
open(path, 'w').write('\n'.join(lines))
PYVFS
fi
# W-IMG2: the boot word `wmplug` opens the plugin board; the hotkey helper (autostart line `hotkey`) and the hidden JARVIS Mini need it.
# Desktop entries only (those with `wmshell`), personal stick only.
if [ "$IMAGE_PROFILE" = personal ]; then
    sed -i '/^[[:space:]]*cmdline:.* wmshell /{/ wmplug /!s/ wmshell / wmplug wmshell /}' "$OUT/limine.conf"
fi
# ROUND LIVE: THE PUBLIC MENU SAYS WHAT THE STICK IS. Entry 1 is the
# live system ("try without installing" -- nothing is written to a disk),
# entry 2 is the same live system with the installer already open
# (`wigapp=`, kernel/ui/kgui.fi: started after taskbar and launcher). The
# other entries keep their order; entry 2 is new, so "Advanced" moves down
# by one on the public stick only.
if [ "$IMAGE_PROFILE" = public ]; then
    python3 - "$OUT/limine.conf" "$BRAND_PRODUCT" <<'PYLIVE' || fehler "das Live-Menue liess sich nicht schreiben"
import sys
path, prod = sys.argv[1], sys.argv[2]
lines = open(path).read().split('\n')
first = '/' + prod
i = lines.index(first)
j = i + 1
while j < len(lines) and lines[j].startswith(' '):
    j += 1
# `vfs` IN BOTH: without it there is no /dev/, and the installer --
# pinned in the taskbar of entry 1, open in entry 2 -- said "no writable
# disk found" with an empty disk attached (measured, tools/usbimg/live.sh).
# vfs only shows the devices; nothing is written until the installer's
# two questions are answered.
for k in range(i + 1, j):
    if lines[k].strip().startswith('cmdline:') and ' vfs ' not in lines[k] + ' ':
        lines[k] = lines[k].replace('modfs osum ', 'modfs osum vfs ', 1)
body = lines[i + 1:j]
lines[i] = '/%s Live (try without installing)' % prod
inst = ['', '/Install %s' % prod]
for l in body:
    if l.strip().startswith('cmdline:'):
        l = l + ' wigapp=/bin/installer'
    inst.append(l)
lines[j:j] = inst
open(path, 'w').write('\n'.join(lines))
PYLIVE
    grep -q "^/Install $BRAND_PRODUCT\$" "$OUT/limine.conf" \
        || fehler "der Menueeintrag 'Install $BRAND_PRODUCT' fehlt"
fi
if [ "$IMAGE_PROFILE" = public ]; then
    python3 -I tools/usbimg/limine_release.py "$OUT/limine.conf" || fehler "the release boot menu could not be filtered"
fi
if [ "$IMAGE_PROFILE" = personal ]; then
    python3 -I tools/usbimg/diagentries.py "$OUT/limine.conf" "$BRAND_PRODUCT" || fehler "the diagnose boot entries could not be written"
fi
BOOTREG_EFI=""
if [ -z "${OSUM_NO_BOOTREG:-}" ] && [ -f tools/bootreg/build.sh ]; then
    bash tools/bootreg/build.sh "$OUT/bootreg" > "$OUT/bootreg.log" 2>&1 \
        || { cat "$OUT/bootreg.log" >&2; fehler "bootreg.efi could not be built"; }
    BOOTREG_EFI="$OUT/bootreg/bootreg.efi"
    [ -s "$BOOTREG_EFI" ] || fehler "bootreg.efi is missing after the build"
    python3 -I tools/brand/bootreg_cfg.py "$BRAND_SLUG" "$BRAND_PRODUCT" "$OUT/bootreg.cfg" \
        || fehler "bootreg.cfg could not be written"
    printf '\n/Register %s in firmware boot menu\n    protocol: efi_chainload\n    path: boot():/EFI/BOOT/bootreg.efi\n' \
        "$BRAND_PRODUCT" >> "$OUT/limine.conf"
else
    sagen "bootreg     skipped (no tools/bootreg/build.sh or OSUM_NO_BOOTREG set): the stick has no register entry"
fi
if [ "${ROOT_FROM_PART:-1}" = 1 ]; then
    python3 -I tools/usbimg/rootmode.py "$OUT/limine.conf" || fehler "rootmode.py failed"
fi
# 24.09.2026: no comment lines on the stick (see section 6).
if grep -qE '^[[:space:]]*#' "$OUT/limine.conf"; then
    fehler "limine.conf enthaelt Kommentarzeilen -- die gehoeren nach docs/STICK-MENUE.md"
fi
zu_lang=$(grep -E '^/' "$OUT/limine.conf" | sed 's|^/*||' | awk 'length($0) > 60')
if [ -n "$zu_lang" ]; then
    fehler "Menueeintrag laenger als 60 Zeichen: $zu_lang"
fi
sagen "menue       $(grep -cE '^/' "$OUT/limine.conf") Eintraege, laengster $(grep -E '^/' "$OUT/limine.conf" | sed 's|^/*||' | awk '{ if (length($0) > m) m = length($0) } END { print m }') Zeichen"

# ================================================== 7. das Abbild
#
# THE PARTITION TABLE: `PARTTAB=gpt|mbr|hybrid` (default gpt).
#
#   gpt     GPT, partition 1 EFI (EF00), partition 2 the root (8300).
#   mbr     a plain MBR: partition 1 FAT32 LBA (0x0C) ACTIVE, 2048 up to
#           the end of the ESP, partition 2 Linux (0x83). No GPT at all.
#   hybrid  the GPT of `gpt`, plus an MBR that carries the same two
#           partitions (0x0C active, 0x83) and a 0xEE entry over the GPT
#           area instead of the protective MBR.
#
# WHY: a Dell OptiPlex 9020 (Haswell, Q87) under UEFI does not find the
# EFI partition of the GPT image ("File System Not Found", empty boot
# list), and boots the MBR variant. The MBR variant starts in QEMU under
# OVMF and SeaBIOS alike.
#
# AND IN EVERY MODE: the FAT boot sector says where it sits. `mkfs.vfat`
# on a separate file writes "hidden sectors = 0" into the BPB; the
# partition starts at 2048, so the field has to say 2048 (`-h`). Firmware
# that trusts the BPB over the partition table found no file system at
# all with the old value.
PARTTAB=${PARTTAB:-gpt}
case "$PARTTAB" in gpt|mbr|hybrid) ;; *) fehler "PARTTAB=$PARTTAB (gpt, mbr oder hybrid)";; esac
ROOT_GZ=0
if [ "${OSBOOT:-1}" = 1 ] && [ "${ROOT_GZ_DISABLE:-0}" != 1 ] && command -v gzip > /dev/null; then
    gzip -9 -n -c "$OUT/root.img" > "$OUT/root.img.gz" || fehler "gzip root.img"
    ROOT_GZ=1
fi
ROOT_RAW_ON_ESP=1
[ "$ROOT_GZ" = 1 ] && [ "${ROOT_FROM_PART:-1}" = 1 ] && [ "${ROOT_RAW_ON_ESP_FORCE:-0}" != 1 ] && ROOT_RAW_ON_ESP=0
KERNEL_GZ=0
if [ "${OSBOOT:-1}" = 1 ] && [ "${KERNEL_GZ_ENABLE:-0}" = 1 ] && command -v gzip > /dev/null; then
    KERNEL_GZ=1
fi
ESP_BYTES=0
[ "$KERNEL_GZ" = 1 ] && ESP_BYTES=$(stat -c%s "$OUT/osum.mb")
ESP_FILES=("$BOOT_LOADER_EFI" "$LIMINE/BOOTX64.EFI" "$LIMINE/limine-bios.sys" "$OUT/osum.mb")
[ "$ROOT_RAW_ON_ESP" = 1 ] && ESP_FILES+=("$OUT/root.img")
for esp_file in "${ESP_FILES[@]}" \
                "$OUT/root.img.gz" "$OUT/limine.conf" "$OUT/osboot.logo" "$OUT/osboot.cfg" "${BOOTREG_EFI:-}"; do
    [ -f "$esp_file" ] && ESP_BYTES=$(( ESP_BYTES + $(stat -c%s "$esp_file") ))
done
ESP_MIN_CLUSTERS=66000
ESP_NEED=$(( (ESP_BYTES * 105 / 100 + 1048575) / 1048576 + 4 + ESP_HEADROOM_MIB ))
[ "$ESP_NEED" -gt "$ESP_MIB" ] && ESP_MIB=$ESP_NEED
FS_MIB=$(( ( $(stat -c%s "$OUT/root.img") + 1048575 ) / 1048576 ))
GES_MIB=$(( ESP_MIB + FS_MIB + 2 ))
rm -f "$IMG"
truncate -s "${GES_MIB}M" "$IMG"

# One MBR partition table, written straight into sector 0 (bytes
# 440..511: disk signature, the four entries, 0x55AA). Entries are
# "boot:type:start:count".
mbr_tafel() { # img entry...
    python3 - "$@" <<'PYMBR'
import struct, sys
img = sys.argv[1]
ents = []
for a in sys.argv[2:]:
    boot, typ, start, count = (int(x, 0) for x in a.split(':'))
    # CHS fields as "beyond 1024 cylinders": every firmware of the last
    # twenty years reads the LBA fields.
    ents.append(struct.pack('<B3sB3sII', boot, b'\xfe\xff\xff', typ,
                            b'\xfe\xff\xff', start, count))
while len(ents) < 4:
    ents.append(b'\0' * 16)
with open(img, 'r+b') as f:
    f.seek(440)
    old = f.read(4)
    sig = old if old != b'\0\0\0\0' else b'OSUM'
    f.seek(440)
    f.write(sig + b'\0\0' + b''.join(ents) + b'\x55\xaa')
PYMBR
}

TOTAL_SEK=$(( GES_MIB * 2048 ))
ESP_SEK=$(( ESP_MIB * 2048 ))
if [ "$PARTTAB" = mbr ]; then
    P1_ANF=2048
    P2_ANF=$(( 2048 + ESP_SEK ))
    mbr_tafel "$IMG" "0x80:0x0C:$P1_ANF:$ESP_SEK" \
        "0x00:0x83:$P2_ANF:$(( TOTAL_SEK - P2_ANF ))" \
        || fehler "MBR-Tafel liess sich nicht schreiben"
else
    sgdisk --clear \
        --new=1:2048:+${ESP_MIB}M --typecode=1:EF00 --change-name=1:"OSUM-EFI" \
        --new=2:0:0              --typecode=2:8300 --change-name=2:"OSUM-ROOT" \
        "$IMG" > "$OUT/sgdisk.log" 2>&1 || {
        cat "$OUT/sgdisk.log" >&2; fehler "sgdisk fehlgeschlagen"; }

    P1_ANF=$(sgdisk --info=1 "$IMG" | grep -oE 'First sector: [0-9]+' | grep -oE '[0-9]+')
    P2_ANF=$(sgdisk --info=2 "$IMG" | grep -oE 'First sector: [0-9]+' | grep -oE '[0-9]+')
    if [ "$PARTTAB" = hybrid ]; then
        P2_END=$(sgdisk --info=2 "$IMG" | grep -oE 'Last sector: [0-9]+' | grep -oE '[0-9]+')
        mbr_tafel "$IMG" "0x00:0xEE:1:$(( P1_ANF - 1 ))" \
            "0x80:0x0C:$P1_ANF:$ESP_SEK" \
            "0x00:0x83:$P2_ANF:$(( P2_END - P2_ANF + 1 ))" \
            || fehler "Hybrid-MBR liess sich nicht schreiben"
    fi
fi

dd if=/dev/zero of="$OUT/esp.img" bs=1M count="$ESP_MIB" status=none
ESP_SPC=1
for spc in 8 4 2; do
    [ $(( ESP_MIB * 2048 / spc )) -ge "$ESP_MIN_CLUSTERS" ] && { ESP_SPC=$spc; break; }
done
mkfs.vfat -F 32 -s "$ESP_SPC" -h "$P1_ANF" -n OSUMEFI "$OUT/esp.img" > "$OUT/vfat.log" 2>&1 \
    || { cat "$OUT/vfat.log" >&2; fehler "mkfs.vfat fehlgeschlagen"; }

mmd -i "$OUT/esp.img" ::/EFI ::/EFI/BOOT ::/boot 2>/dev/null
mcopy -i "$OUT/esp.img" "$BOOT_LOADER_EFI" ::/EFI/BOOT/BOOTX64.EFI || fehler "mcopy BOOTX64"
if [ "${OSBOOT:-1}" = 1 ]; then
    mmd -i "$OUT/esp.img" ::/EFI/limine
    mcopy -i "$OUT/esp.img" "$LIMINE/BOOTX64.EFI" ::/EFI/limine/BOOTX64.EFI || fehler "mcopy limine fallback"
    python3 tools/bootloader/mkcfg.py "$OUT/limine.conf" "$OUT/osboot-esp.cfg" --menu hidden --keywait 300 --logo /osboot.logo --limine-first > /dev/null \
        || fehler "osboot.cfg with boot entries could not be written"
    mcopy -i "$OUT/esp.img" "$OUT/osboot-esp.cfg" ::/osboot.cfg || fehler "mcopy osboot.cfg"
    mcopy -i "$OUT/esp.img" "$OUT/osboot.logo" ::/osboot.logo || fehler "mcopy osboot.logo"
fi
mcopy -i "$OUT/esp.img" "$LIMINE/limine-bios.sys" ::/limine-bios.sys || fehler "mcopy bios.sys"
if [ -n "$BOOTREG_EFI" ]; then
    mcopy -i "$OUT/esp.img" "$BOOTREG_EFI" ::/EFI/BOOT/bootreg.efi || fehler "mcopy bootreg.efi"
    mcopy -i "$OUT/esp.img" "$OUT/bootreg.cfg" ::/EFI/BOOT/bootreg.cfg || fehler "mcopy bootreg.cfg"
fi
mcopy -i "$OUT/esp.img" "$OUT/limine.conf" ::/limine.conf || fehler "mcopy conf"
mcopy -i "$OUT/esp.img" "$OUT/limine.conf" ::/boot/limine.conf || fehler "mcopy conf2"
kernel_publish "$OUT/esp.img" "$OUT/osum.mb" "$KERNEL_GZ" || fehler "kernel_publish"
[ "$ROOT_RAW_ON_ESP" = 1 ] && { mcopy -i "$OUT/esp.img" "$OUT/root.img" ::/root.img || fehler "mcopy wurzel"; }
[ "$ROOT_GZ" = 1 ] && { mcopy -i "$OUT/esp.img" "$OUT/root.img.gz" ::/root.img.gz || fehler "mcopy root.img.gz"; }

dd if="$OUT/esp.img" of="$IMG" bs=512 seek="$P1_ANF" conv=notrunc status=none
dd if="$OUT/root.img" of="$IMG" bs=512 seek="$P2_ANF" conv=notrunc status=none

"$LIMINE/limine" bios-install "$IMG" > "$OUT/limine.log" 2>&1 \
    || { cat "$OUT/limine.log" >&2; fehler "limine bios-install fehlgeschlagen"; }
if [ "${OSBOOT:-1}" = 1 ]; then
    python3 tools/bootloader/biosinstall.py "$IMG" "$OUT/osboot-bios/osboot-stage0.bin" "$OUT/osboot-bios/osboot-stage2.bin" \
        >> "$OUT/osboot-bios.log" 2>&1 \
        || { cat "$OUT/osboot-bios.log" >&2; fehler "osboot bios install failed"; }
fi

ln -sf "$(basename "$IMG")" "$IMG_ALT"

sagen "abbild      $IMG"
sagen "            (alter Name als Verweis: $IMG_ALT)"
sagen "            $(stat -c%s "$IMG") Oktette (${GES_MIB} MiB), $PARTTAB, EFI ${ESP_MIB} MiB + Wurzel ${FS_MIB} MiB"
sagen "            auf den Stick:  sudo dd if=$IMG of=/dev/sdX bs=4M conv=fsync status=progress"
exit 0
# A-002 (24.09.2026): `initsh`. Since RUNDE K13 the kernel starts
# /sbin/init when the image has one, and init reads `/etc/ziel` = grafik
# from this image. Without `gfx` there is no graphics, init finds no
# service, and shuts the machine down -- this entry gave NO command line
# ("init: target=grafik", "init: herunterfahren", measured in
# tools/stick/run.sh). `initsh` is the kernel's own word for "the shell is
# the first process"; the same holds for the `netlauf` entry below.
