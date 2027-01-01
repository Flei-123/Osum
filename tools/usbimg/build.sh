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
ESP_MIB=${ESP_MIB:-0}
ESP_HEADROOM_MIB=${ESP_HEADROOM_MIB:-24}
if [ "${HP_STICK:-0}" = 1 ] || [ "${IMAGE_PROFILE:-}" = test ]; then : "${BOOT_KERNEL_COPY:=1}"; fi
FS_BLOCKS_DEFAULT=98304
[ "${BOOT_KERNEL_COPY:-0}" = 1 ] && FS_BLOCKS_DEFAULT=114688
[ -n "${FS_BLOCKS:-}" ] && FS_BLOCKS_SET=1
FS_BLOCKS=${FS_BLOCKS:-$FS_BLOCKS_DEFAULT}
[ "${ROOT_SLIM:-0}" = 1 ] && FS_BLOCKS=${FS_BLOCKS_SLIM:-78000}   # see ROOT_SLIM below
FS_INODES_DEFAULT=4096
FS_KARTEN_DEFAULT=1024
[ "${HP_STICK:-0}" = 1 ] && { FS_INODES_DEFAULT=4096; FS_KARTEN_DEFAULT=1024; }
VM_ROOT_PART_MIB=512
[ "${VM_IMAGE:-0}" = 1 ] && : "${ROOT_PART_MIB:=$VM_ROOT_PART_MIB}"
ROOT_PART_MIB=${ROOT_PART_MIB:-0}
FS_INODES=${FS_INODES:-$FS_INODES_DEFAULT}
FS_KARTEN=${FS_KARTEN:-$FS_KARTEN_DEFAULT}

mkdir -p "$OUT"
#
#   OSUM_BRAND_PRODUCT="Xoffi OS" bash tools/usbimg/build.sh /tmp/bau
#
fehler() { printf '== %s\n' "$*" >&2; exit 1; }
. tools/lib/brand.sh
. tools/lib/kernel_publish.sh
brand_load . || fehler "editions/standard.conf laesst sich nicht lesen"
RENDERED="$OUT/rendered"
rm -rf "$RENDERED"
for r_ in locale assets/shapes assets/apps; do
    brand_render "$r_" "$RENDERED/$r_" > /dev/null \
        || fehler "brand placeholders in $r_ could not be rendered"
done

# ============================================ IMAGE PROFILES
#
#   IMAGE_PROFILE=universal the ONE standard image (delivery stick for every
#                           device): boots straight to the desktop as root,
#                           no account, no password, no sign-in screen; the
#                           installer creates the real account on the disk.
#                           Preinstalled jarvisd package, bridge settings
#                           (JARVIS_CONF, default assets/jarvis/permissions-dell-dev.conf)
#                           and the enrollment token (JARVIS_ENROLL_TOKEN, default
#                           /root/.secrets/osum-enroll.token). IMAGE_ID=universal
#                           selects it. Never published.
#   IMAGE_PROFILE=public    the DOWNLOAD image (built ONLY through
#                           tools/usbimg/publish.sh): universal without any
#                           bridge part or package.
#   IMAGE_PROFILE=test      (default) internal acceptance image of the gates:
#                           root plus the generic test account from
#                           tools/usbimg/testaccount.conf, normal sign-in screen.
#                           Never delivered.
#
# The default stays `test` because the acceptance runs in this tree build
# through this script and sign in with the test account. Every delivered or
# published image is checked by tools/usbimg/pubcheck.py: root only.
IMAGE_PROFILE=${IMAGE_PROFILE:-$([ "${IMAGE_ID:-}" = universal ] && echo universal || echo test)}
UNIVERSAL=0
case "$IMAGE_PROFILE" in
    dev) IMAGE_PROFILE=test ;;
    release) IMAGE_PROFILE=public ;;
    universal) IMAGE_PROFILE=public; UNIVERSAL=1 ;;
esac
case "$IMAGE_PROFILE" in
    test|public) ;;
    *) fehler "IMAGE_PROFILE=$IMAGE_PROFILE (test, release/public or universal)" ;;
esac
[ "${IMAGE_ID:-}" != universal ] || [ "$UNIVERSAL" = 1 ] \
    || fehler "IMAGE_ID=universal needs IMAGE_PROFILE=universal (no test account in a delivered image)"
# r1423: a delivered image trusts only the release module key: kernel and user programs
# (drvctl) compile against a release policy, and every package it carries is signed with
# that key too (all signing tools read OSUM_MODULE_SEED).
# Every other image may end up on real hardware: "transition" trusts the dev key as well but ignores testmode=1, so no
# settings file can switch the signature check off. Only gate kernels use the "test" profile.
KEY_PROFILE=transition
if [ "$IMAGE_PROFILE" = public ]; then
    [ "${OSUM_KEYLOG:-off}" = off ] || fehler "a delivered image must not log keys: unset OSUM_KEYLOG"
    KEY_PROFILE=release
    export OSUM_MODULE_SEED=${OSUM_MODULE_SEED:-$(python3 tools/module/signkey.py seed release)}
    [ -r "$OSUM_MODULE_SEED" ] || fehler "release image needs the release module seed $OSUM_MODULE_SEED (set OSUM_KEY_DIR)"
    KEYLIB_DIR=$(mktemp -d)
    trap 'rm -rf "$KEYLIB_DIR"' EXIT
    . tools/lib/keyprofile.sh
    keyprofile_lib release "${FIRNLIB:-lib}" "$KEYLIB_DIR" || fehler "release key policy failed"
fi
. tools/usbimg/devparts.sh
. tools/usbimg/presets.sh
. tools/unterbau/devstones.sh
DEVSTONES_DEFAULT=${DEVSTONES_DEFAULT:-/root/stones}
DEVTOOLS=${DEVTOOLS:-${HP_STICK:-0}}
if [ -z "${STONES+set}" ] && [ "$IMAGE_PROFILE" = test ] && [ "$DEVTOOLS" = 1 ] && [ -r "$DEVSTONES_DEFAULT/python3" ]; then STONES=$DEVSTONES_DEFAULT; fi
if [ "$IMAGE_PROFILE" = public ]; then ROOT_FROM_PART=${ROOT_FROM_PART:-0}; fi
# LCSH (LC-006): busybox as /bin/sh. musl's system() and popen() run "/bin/sh -c ..." and Osum's own shell has no -c, so a
# Linux program that starts a command (Firefox helpers, git, make, scripts with #!/bin/sh) needs a POSIX sh at that path.
#   BBSH=1     /bin/sh = busybox (dynamic musl, hard link of /bin/busybox) + /lib/ld-musl-x86_64.so.1; the Osum shell moves to /bin/osh
#              (login shell in /etc/passwd, Terminal window via /bin/term, inittab console, initsh/netlauf boot entries)
#   BBSH=0     /bin/sh stays the Osum shell (the public image, test images)
#   BBSH=auto  (default) 1 for IMAGE_PROFILE=test when BBDYN and the musl libc exist, else 0
# Cost on the stick: busybox + musl libc, measured in the report (about 1.7 MiB of the free space).
BBDYN=${BBDYN:-/root/bbdyn/busybox}
BBLIBC=${BBLIBC:-assets/musl/ld-musl-x86_64.so.1}
[ -r "$BBLIBC" ] || BBLIBC=/usr/lib/x86_64-linux-musl/libc.so
BBSH=${BBSH:-auto}
if [ "$BBSH" = auto ]; then
    BBSH=0
    [ "$IMAGE_PROFILE" = test ] && [ -r "$BBDYN" ] && [ -r "$BBLIBC" ] && BBSH=1
fi
if [ "$BBSH" = 1 ]; then
    [ -r "$BBDYN" ] && [ -r "$BBLIBC" ] || { echo "== BBSH=1 but busybox ($BBDYN) or musl libc ($BBLIBC) is missing" >&2; exit 1; }
    LOGIN_SHELL=/bin/osh
else
    LOGIN_SHELL=/bin/sh
fi
if [ "$UNIVERSAL" = 1 ]; then
    JARVIS_CONF=${JARVIS_CONF:-assets/jarvis/permissions-dell-dev.conf}
    JARVIS_ENROLL_TOKEN=${JARVIS_ENROLL_TOKEN:-/root/.secrets/osum-enroll.token}
    [ -z "${JARVIS_DEVICE_KEY:-}" ] \
        || fehler "JARVIS_DEVICE_KEY does not belong in the universal image (devices enroll with the token)"
    [ -s "$JARVIS_ENROLL_TOKEN" ] || fehler "universal image needs JARVIS_ENROLL_TOKEN ($JARVIS_ENROLL_TOKEN is missing)"
elif [ "$IMAGE_PROFILE" = public ]; then
    [ -z "${JARVIS_CONF:-}" ] \
        || fehler "JARVIS_CONF gehoert nicht in das oeffentliche Abbild"
    [ -z "${JARVIS_DEVICE_KEY:-}" ] \
        || fehler "JARVIS_DEVICE_KEY gehoert nicht in das oeffentliche Abbild"
    [ -z "${JARVIS_ENROLL_TOKEN:-}" ] \
        || fehler "JARVIS_ENROLL_TOKEN does not belong in the public image"
fi
if [ "$IMAGE_PROFILE" = public ]; then
    [ -z "${TEST_USER_PW+set}" ] \
        || fehler "TEST_USER_PW does not belong in the public image"
    KONTO=root
    KONTO_NAME=root
    AUTOLOGIN=1
elif [ "${LIVE_ROOT:-0}" = 1 ]; then
    KONTO=root
    KONTO_NAME=root
    AUTOLOGIN=1
    PW_ROOT=''
else
    . tools/usbimg/testaccount.conf
    KONTO=$TEST_USER
    KONTO_NAME=$TEST_USER_NAME
fi

IMG="$OUT/${BRAND_FILE}-usb.img"
IMG_ALT="$OUT/${BRAND_SLUG}-usb.img"

ph() { printf '%s\t%s\n' "$SECONDS" "$*" >> "$OUT/phases.log"; }
sagen() { printf '   %s\n' "$*"; ph "$*"; }

for w in sgdisk mkfs.vfat mmd mcopy python3; do
    command -v "$w" >/dev/null 2>&1 || fehler "$w fehlt"
done

# ============================================================ 1. Kern
: > "$OUT/phases.log"; ph start
ph firnenv
bash tools/build-kernel.sh "$OUT/osum.mb" --stufe "$STUFE" --product --key-profile "$KEY_PROFILE" > "$OUT/k.log" 2>&1 \
    || { tail -20 "$OUT/k.log" >&2; fehler "the kernel cannot be built"; }
sagen "kern        $(stat -c%s "$OUT/osum.mb") Oktette"

#     bash tools/mkfsfi/mkfs.sh list <root.img>
#
PROGS_GIVEN=${PROGS:-}
. tools/usbimg/stdapps.sh
PROGS=${PROGS:-"desktop taskbar settings launcher explorer netview \
taskmgr installer dualcli locate edit nedit trashbin sh env which xargs echo ls cat ps uname date df mkdir rm cp mv \
grep head tail wc find du chmod id whoami install opk mount umount sync \
touch true false sleep kill sort uniq rmdir tar \
dhcp netd ping log dmesg klog klogd host ota fsck jsig pollbr reboot shutdown power fas \
glogin lock login passwd su chown idlelock powerd init svc term shasum noise \
orientbus act settingsd axd sntp accountcli devname edition pdfview open certus store stored mediad presentlog sysinfo hwinv hwprofile massren privacy welcome elevate msgbox runbox cliphist xclip charmap devmgr camera deskicons vplay snip osk apprights wmplug hotkeyd wlanpersist drvctl drvfeed lspci wlanctl backup backupd recover resetsys oobe screenreader xfx xfxd sysextd lxapp foreigninst vaultd vaultctl vaultprompt vaultui dialogd zenity portald"}
PRESET_PACKAGES=${PRESET_PACKAGES-$(preset_default "$([ "$UNIVERSAL" = 1 ] && echo universal || echo "$IMAGE_PROFILE")")}
for preset_ in $PRESET_PACKAGES; do
    case " $(preset_known) " in *" $preset_ "*) ;; *) fehler "PRESET_PACKAGES: unknown package $preset_" ;; esac
done
PACKAGED_PROGS=""
for preset_ in $PRESET_PACKAGES; do
    PACKAGED_PROGS="$PACKAGED_PROGS $(preset_payload_progs "$preset_") $(preset_payload_apps "$preset_")"
    PROGS="$PROGS $(preset_payload_progs "$preset_")"
done
SOCIAL=${SOCIAL:-$([ "$IMAGE_PROFILE" = test ] && echo 1 || echo 0)}
[ "$SOCIAL" = 1 ] && PROGS="$PROGS social soclocal melder freunde partyrun"
if [ "$DEVTOOLS" = 1 ]; then
    for dev_prog_ in $(devparts prog); do [ "$dev_prog_" = odbd ] || PROGS="$PROGS $dev_prog_"; done
fi
# ODB=1 (debug build): the debug agent is one more program in /bin
[ "${ODB:-0}" = 1 ] && PROGS="$PROGS odbd"
if [ "$IMAGE_PROFILE" = public ]; then
    for dev_prog_ in $(devparts prog); do PROGS=" $PROGS "; PROGS=${PROGS// $dev_prog_ / }; done
fi
# Smaller test images pass their own PROGS: they get no default apps.
[ -n "$PROGS_GIVEN" ] || PROGS="$PROGS $STANDARD_APPS"
PROGS=$(echo $PROGS)
case " $PROGS " in *" xfx "*) case " $PROGS " in *" wayd "*) ;; *) PROGS="$PROGS wayd" ;; esac; case " $PROGS " in *" xfxd "*) ;; *) PROGS="$PROGS xfxd" ;; esac ;; esac

APPS=${APPS:-"fetch crashd ipprint printd rootsctl smbctl netcheck eapd pulsed"}
[ "$SOCIAL" = 1 ] && APPS="$APPS socfleitec"
for preset_ in $PRESET_PACKAGES; do APPS="$APPS $(preset_payload_apps "$preset_") $(preset_helper_apps "$preset_")"; done
APPS=$(echo $APPS)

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
# The browser is part of the base system: only CERTUS_BUILD=0 gives an image with the placeholder instead.
if [ "${CERTUS_BUILD:-1}" = 0 ]; then
    [ "${IMAGE_PROFILE:-}" != public ] || { echo "== CERTUS_BUILD=0 is for test images, not the public profile" >&2; exit 1; }
elif [[ " $PROGS " == *" certus "* ]]; then
    if [ -z "$CERTUS_REAL" ] && ! CERTUS_REAL=$(bash tools/certus/ensure.sh 2>"$OUT/certus.ensure.log"); then
        cat "$OUT/certus.ensure.log" >&2
        echo "== the Certus browser does not build; CERTUS_BUILD=0 builds a test image without it" >&2
        exit 1
    fi
    [ -s "$CERTUS_REAL" ] || { echo "== CERTUS=$CERTUS_REAL is empty or missing" >&2; exit 1; }
fi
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
# the compositor on the graphics card: dynamically linked (Mesa), started only with /etc/gpudesk.on
FIRN_VERSION="$FIRN_VERSION_USED" bash tools/gpudesk/build.sh gpudesk "$OUT/gpudesk.elf" > "$OUT/gpudesk.err" 2>&1 \
    || fehler "gpudesk does not build: $(tail -3 "$OUT/gpudesk.err")"
gebaut="$gebaut gpudesk"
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
    PW_ROOT=''
    PW_KONTO=''
else
    PW_ROOT=${PW_ROOT-$TEST_ROOT_PW}
    PW_KONTO=$TEST_USER_PW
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

sagen "profil      $IMAGE_PROFILE$([ "$UNIVERSAL" = 1 ] && echo " (universal)")"
if [ "$KONTO" = root ]; then
    sagen "accounts    1 (root, no password), signed in automatically: root"
else
    sagen "accounts    2 (root, $KONTO), PBKDF2 $PW_RUNDEN rounds, random salt per account"
    sagen "            initial password $KONTO='$PW_KONTO' root='$PW_ROOT' -- change with passwd"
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
. tools/themebook/themefield.sh
theme_tool > /dev/null || { echo "the theme reader does not build" >&2; exit 1; }
lies_preset() {
    theme_field "assets/themes/$THEMA.theme" "$1"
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
channel=dev
EOFOTA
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

if [ "$IMAGE_PROFILE" = test ]; then
    JARVIS_CONF=${JARVIS_CONF:-assets/jarvis/permissions-hp.conf}
fi
if [ "${HP_STICK:-0}" = 1 ] && [ "$IMAGE_PROFILE" = test ]; then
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
    case " $PACKAGED_PROGS " in *" $p "*) continue ;; esac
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
if { [ "$IMAGE_PROFILE" = test ] || [ "$UNIVERSAL" = 1 ]; } && [ "${COMPAT_WLAN:-1}" = 1 ] && [ -z "${DRIVER_TIERS+set}" ] && [ -z "${COMPAT_PACKAGES:-}" ]; then
    DRIVER_TIERS=native+compat
    COMPAT_PACKAGES="$OUT/compat-wlan"
    bash compat/linuxkpi/wifipkgs.sh "$COMPAT_PACKAGES" > "$OUT/compat-wlan.log" 2>&1 || fehler "compat WLAN packages failed, see $OUT/compat-wlan.log (COMPAT_WLAN=0 skips them)"
fi
. tools/lib/tiers.sh
tiers_validate || exit 2
mapfile -t TIER_ARGS < <(tiers_stage_args "$OUT")
[ "${#TIER_ARGS[@]}" -gt 0 ] && ARGS+=("${TIER_ARGS[@]}")
sagen "driver tiers $DRIVER_TIERS"
ARGS+=(/etc/wallpapers/ "/etc/wallpapers/sea.jpg=assets/wallpaper-sea.jpg@0644")
for w_ in assets/wallpapers/*.wall assets/wallpapers/*.jpg; do
    ARGS+=("/etc/wallpapers/$(basename "$w_")=$w_@0644")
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
for s_ in assets/themes/*.theme; do
    ARGS+=("/etc/themes/$(basename "$s_")=$s_")
done
python3 -I tools/brand/editionprofile.py . "$OUT/editions" || exit 2
ARGS+=(/etc/editions/ "/etc/editions/index=$OUT/editions/index")
for e_ in $(cat "$OUT/editions/index"); do
    ARGS+=("/etc/editions/$e_/" "/etc/editions/$e_/edition.conf=$OUT/editions/$e_/edition.conf")
done
# /etc/wallpaper is what the desktop, the lock screen and the sign-in screen paint; the user's own picture replaces it.
# The first one is the wallpaper of the standard edition, like editionio.fi does it on the device.
# IMAGE_NO_WALLPAPER=1 leaves it out (the gradient of the scheme).
if [ "${IMAGE_NO_WALLPAPER:-0}" != "1" ]; then
    wall_=$(sed -n 's/^wallpaper=//p' "$OUT/editions/standard/edition.conf")
    wall_src_=""
    for a_ in "${ARGS[@]}"; do
        case "$a_" in "/etc/wallpapers/$wall_="*) wall_src_=${a_#*=} ;; esac
    done
    [ -n "$wall_src_" ] || fehler "editions/standard.conf: no wallpaper '$wall_' below /etc/wallpapers"
    ARGS+=("/etc/wallpaper=$wall_src_")
    echo "   wallpaper  $wall_ (${wall_src_%@*})"
fi
ARGS+=(/etc/netview/)
for q in $SYMBOLE; do ARGS+=("/etc/netview/$q=$OUT/icons/$q"); done
ARGS+=(/usr/ /usr/share/ /usr/share/locale/
       /usr/share/locale/en/ "/usr/share/locale/en/messages=$RENDERED/locale/en/messages"
       /usr/share/locale/de/ "/usr/share/locale/de/messages=$RENDERED/locale/de/messages")
ARGS+=(/usr/share/hwdata/)
for hw_ in pci.ids usb.ids acpi.ids COPYING SOURCES; do ARGS+=("/usr/share/hwdata/$hw_=assets/hwdata/$hw_"); done
rm -rf "$OUT/appreg"
python3 -I tools/appreg/build.py "$PWD" "$OUT/appreg" > "$OUT/appreg.log" 2>&1 || { echo "appreg registry failed"; tail -5 "$OUT/appreg.log"; exit 1; }
for preset_ in $(preset_known); do
    preset_has "$preset_" && continue
    for reg_id_ in $(preset_appreg_ids "$preset_"); do rm -rf "$OUT/appreg/usr/share/appreg/$reg_id_"; done
done
while read -r reg_spec_; do ARGS+=("$reg_spec_"); done < <(bash tools/appreg/specs.sh "$OUT/appreg")
if [[ " $PROGS " == *" wayd "* ]]; then
    mkdir -p "$OUT/wayd-km"
    python3 tools/wayland/genkeys.py --keymaps "$OUT/wayd-km" > "$OUT/wayd-km.log" 2>&1 || { echo "wayd keymaps failed"; tail -5 "$OUT/wayd-km.log"; exit 1; }
    ARGS+=(/usr/share/wayd/ "/usr/share/wayd/keymap-us.xkb=$OUT/wayd-km/keymap-us.xkb" "/usr/share/wayd/keymap-de.xkb=$OUT/wayd-km/keymap-de.xkb")
fi
#
#     bash tools/mkfsfi/mkfs.sh list root.img | grep /users/
#         /users/ /users/root/ /users/root/config/ ...
#         (no /users/<test account>)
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
# ROOT_SLIM=1 (Dell, 07.10.2026): the root file system carries NO copy of the boot files. They are only
# there for the installer to copy onto another disk; a stick that is already installed does not need them. They
# are 8.8 MB of a 44 MB root, and the Dell stick's 96 MiB EFI partition cannot hold the old root, the new root and
# the kernel at once (tools: /root/abbilder/dell-update.py says "TIGHT DOES NOT FIT"). The slim root is 38 MiB. The
# installer entry of this image cannot install; use the normal image for that.
# r1223: BOOT_KERNEL_COPY=0 (default) leaves the 9.4 MB kernel copy /boot/osum.mb OUT of the root. The stick carries the
# kernel on its EFI partition and the installer mounts that partition to copy it (instkern.kern_quelle). Only a boot
# WITHOUT such a medium (QEMU -kernel/-initrd gates that run the installer) needs BOOT_KERNEL_COPY=1.
BOOTK=()
[ "${BOOT_KERNEL_COPY:-0}" = 1 ] && BOOTK=("/boot/osum.mb=$OUT/osum.mb")
BOOT_MENU_ENV=(IMAGE_PROFILE="$IMAGE_PROFILE" BRAND_PRODUCT="$BRAND_PRODUCT" ROOT_FROM_PART="${ROOT_FROM_PART:-1}")
env "${BOOT_MENU_ENV[@]}" bash tools/usbimg/bootmenu.sh "$OUT/osboot.cfg" || fehler "the boot menu could not be written"
python3 -I tools/usbimg/diskmenu.py "$OUT/osboot.cfg" "$OUT/osboot-disk.cfg" || fehler "the installed-disk boot menu could not be written"
bash tools/bootloader/build.sh "$OUT/osboot.efi" > "$OUT/osboot-build.txt" 2>&1 || fehler "osboot build failed"
python3 tools/bootloader/mklogo.py assets/brand/signet-1024.png "$OUT/osboot.logo" > /dev/null || fehler "osboot logo conversion failed"
BOOT_LOADER_EFI="$OUT/osboot.efi"
bash tools/bootloader/build-bios.sh "$OUT/osboot-bios" > "$OUT/osboot-bios.log" 2>&1 \
    || { cat "$OUT/osboot-bios.log" >&2; fehler "osboot bios build failed"; }
BOOTO=("/boot/osboot.cfg=$OUT/osboot-disk.cfg" "/boot/osboot.logo=$OUT/osboot.logo"
       "/boot/osboot-stage0.bin=$OUT/osboot-bios/osboot-stage0.bin"
       "/boot/osboot-stage2.bin=$OUT/osboot-bios/osboot-stage2.bin")
if [ "${ROOT_SLIM:-0}" != 1 ]; then
ARGS+=(/boot/ "${BOOTK[@]}" "${BOOTO[@]}"
       "/boot/BOOTX64.EFI=$BOOT_LOADER_EFI")
fi
#
cat > "$OUT/inittab" <<'EOFTAB'
sh:konsole:ctrl:/bin/sh
hwinv:grafik:once:/bin/hwinv -d /var/jarvis/hwinv.txt
vaultd:grafik:respawn:/bin/vaultd
crashd:*:respawn:/bin/crashd
eapd:*:respawn:/bin/eapd
EOFTAB
# Always: the installer copies this root (and inittab) onto a larger NVMe partition; the fs bitmap only covers
# the image size, so without the grow an installed system keeps 2 GiB of an 8 GiB partition. On a raw root.img
# that already fills its device the grow reports nothing to do.
printf 'fsgrow:grafik:once:/bin/ota system grow bg\n' >> "$OUT/inittab"
[ "$BBSH" = 1 ] && sed -i 's|^sh:konsole:ctrl:/bin/sh$|sh:konsole:ctrl:/bin/osh|' "$OUT/inittab"
printf 'grafik
' > "$OUT/ziel"
ARGS+=("/etc/inittab=$OUT/inittab" "/etc/ziel=$OUT/ziel")
ARGS+=("/bin/hwsnap=$ROOT/assets/scripts/hwsnap.sh@0755:0:0")
# ODB=1: DEBUG BUILD ONLY (docs/ODB.md). The debug agent odbd listens on COM2 (/dev/odb0), is started by kgui (a second copy from init would fight for COM2), and is
# enabled by /etc/odb.conf (enable=1). The shared secret is read from ODB_TOKEN_FILE (default /root/abbilder/odb.token,
# see `tools/vbox/run.sh odb-token`). The default release image has NO agent, no token, no odb.conf.
if [ "${ODB:-0}" = 1 ]; then
    ODB_TOKEN_FILE=${ODB_TOKEN_FILE:-/root/abbilder/odb.token}
    [ -s "$ODB_TOKEN_FILE" ] || { echo "ODB=1: token file $ODB_TOKEN_FILE missing (tools/vbox/run.sh odb-token)" >&2; exit 1; }
    printf 'enable=1\n' > "$OUT/odb.conf"
    ARGS+=("/etc/odb.token=$ODB_TOKEN_FILE@0600:0:0" "/etc/odb.conf=$OUT/odb.conf@0644:0:0")
    echo "build.sh: ODB=1 -- debug agent odbd enabled (COM2), token from $ODB_TOKEN_FILE"
fi
DBGSRV_DEFAULT=0; [ "$IMAGE_PROFILE" = test ] && DBGSRV_DEFAULT=$DEVTOOLS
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
ARGS+=(/etc/ssl/ /var/ /var/log/)
preset_has jarvisd && ARGS+=(/etc/jarvis/ /var/jarvis/)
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
# 04.10.2026 (Boss, explicit): on the test stick Jarvis may read and
# press through the accessibility tree without a person at the keyboard for
# every call. Still dry-run first (dryfirst jarvis stays); the public image
# keeps the plain rules.
cp -f etc/orientbus/policy "$OUT/policy"
if [ "$IMAGE_PROFILE" = test ]; then
    printf '\n# test stick: Jarvis may use the accessibility tree\nallow jarvis a11y.* write\n' >> "$OUT/policy"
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
       "/etc/actions.d/sysext.actions=etc/actions.d/sysext.actions"
       "/etc/store.conf=etc/store.conf")
# Linux programs resolve "localhost" and the own host name from this file instead of waiting for DNS
cp -f etc/hosts "$OUT/hosts"
ARGS+=("/etc/hosts=$OUT/hosts@0644")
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
if [ "$SOCIAL" = 1 ]; then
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
fi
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
# WLAN-8265 (HP EliteBook): bundle Intel's firmware on the test and universal sticks (not public). Pin, cache and licence handling live in
# tools/usbimg/wlanfw.sh (shared with the OTA dev feed); the blob is copied unmodified to /lib/firmware/intel/iwlwifi/.
WLAN_FW_ARGS=()
if [ "$IMAGE_PROFILE" != public ] || [ "$UNIVERSAL" = 1 ]; then
    mapfile -t WLAN_FW_ARGS < <(bash tools/usbimg/wlanfw.sh)
fi
if [ "${#WLAN_FW_ARGS[@]}" -gt 0 ]; then
    ARGS+=(/lib/firmware/ /lib/firmware/intel/ /lib/firmware/intel/iwlwifi/ "${WLAN_FW_ARGS[@]}")
    FW_DIRS_DONE=1
    sagen "wlan fw     iwlwifi-8265-36.ucode (pinned) to /lib/firmware/intel/iwlwifi/"
else
    sagen "wlan fw     not bundled (file or SHA pin missing, or plain public image)"
fi
# Bluetooth firmware (Intel AX201 and friends, Realtek RTL8852BU): pinned files from tools/usbimg/btfw.tsv, test and universal sticks. Cache: tools/bt/fetchfw.sh.
if [ "$IMAGE_PROFILE" != public ] || [ "$UNIVERSAL" = 1 ]; then
    mapfile -t BT_FW_ARGS < <(bash tools/usbimg/btfw.sh)
    if [ "${#BT_FW_ARGS[@]}" -gt 0 ]; then
        [ "${FW_DIRS_DONE:-0}" = 1 ] || ARGS+=(/lib/firmware/)
        # mkfs creates no parent directories: every pinned file's linux-firmware directory (intel/, rtl_bt/) must come first.
        # A directory that is already there is left alone (python and firn mkfs both).
        for fw_arg in "${BT_FW_ARGS[@]}"; do ARGS+=("$(dirname "${fw_arg%%=*}")/"); done
        ARGS+=("${BT_FW_ARGS[@]}")
        sagen "bt fw       ${#BT_FW_ARGS[@]} pinned Bluetooth firmware file(s) below /lib/firmware/"
    else
        sagen "bt fw       not bundled (no pinned file in the cache)"
    fi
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
# test image is Vienna (60 minutes + EU summer time) with the network
# clock on; the public image is UTC with it OFF -- a download that asks a
# server by itself on first start is the thing the public image avoids.
# The universal stick boots with `tz=60 tzrule=eu` and calls home anyway
# (enrollment), so it gets the Vienna zone and the network clock too:
# offset=0 here overrode the boot zone and the Surface showed UTC (09.12.).
if [ "$IMAGE_PROFILE" = public ] && [ "$UNIVERSAL" != 1 ]; then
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
printf '# /etc/mouse.conf -- written by settingsd (keys mouse.*)\nspeed=100\naccel=true\nnatural=false\ngestures=true\n' > "$OUT/mouse.conf"
# W-TPSET2: touchpad defaults like Windows 11 (tap on, two-finger tap = right click, tap-and-drag on, corner off,
# "down motion scrolls down", momentum on, pinch on, three/four finger swipe = apps + desktop). settingsd rewrites it.
printf '# /etc/touchpad.conf -- written by settingsd (keys touchpad.*)\ntap=true\ntap2=true\ndrag=true\ncorner=true\nnatural=true\nscrollspeed=100\nmomentum=true\npinch=true\nscroll=true\nswipe3=1\nswipe4=1\ntyping=true\nenabled=true\n' > "$OUT/touchpad.conf"
printf '# /etc/power.conf -- written by settingsd (keys power.*), read by powerd\nlid_bat=sleep\nlid_ac=sleep\nscreen_bat=300\nscreen_ac=600\nstandby_bat=900\nstandby_ac=0\nprofile_bat=save\nprofile_ac=balanced\n' > "$OUT/power.conf"
ARGS+=("/etc/mouse.conf=$OUT/mouse.conf" "/etc/touchpad.conf=$OUT/touchpad.conf" "/etc/power.conf=$OUT/power.conf")
# REMOTE INPUT (click/type through the bridge) MUST NEVER BE ON IN A PUBLIC
# IMAGE: refuse the build if the permissions file says `input = yes` there.
if [ "$IMAGE_PROFILE" = public ] && [ "$UNIVERSAL" != 1 ] && grep -Eq '^[[:space:]]*input[[:space:]]*=[[:space:]]*yes' "$OUT/permissions.conf"; then
    fehler "input = yes gehoert nicht in das oeffentliche Abbild"
fi
if [ "$IMAGE_PROFILE" = public ] && [ "$UNIVERSAL" != 1 ] && grep -Eq '^[[:space:]]*(devmode[[:space:]]*=[[:space:]]*yes|screenshot[[:space:]]*=[[:space:]]*always)' "$OUT/permissions.conf"; then
    fehler "devmode = yes / screenshot = always does not belong in the public image"
fi
sagen "fernsteuerung (input) $(grep -Eq '^[[:space:]]*input[[:space:]]*=[[:space:]]*yes' "$OUT/permissions.conf" && echo ja || echo nein)"
preset_has jarvisd && ARGS+=("/etc/jarvis/permissions.conf=$OUT/permissions.conf")
if ! preset_has jarvisd && [ -n "${JARVIS_DEVICE_KEY:-}${JARVIS_ENROLL_TOKEN:-}" ]; then
    fehler "JARVIS_DEVICE_KEY / JARVIS_ENROLL_TOKEN need the jarvisd package in PRESET_PACKAGES"
fi
# PRE-PAIRED DEVICE KEY (test image only). The seed was generated on
# the JARVIS server and its public key is already registered there
# (bridge /bridge/pair what=preauth), so the helper signs in right
# after boot -- nobody has to type `jarvisctl pair <code>` at the
# machine. Mode 600: jsig refuses a key others can read.
if [ -n "${JARVIS_DEVICE_KEY:-}" ]; then
    [ -s "$JARVIS_DEVICE_KEY" ] || fehler "JARVIS_DEVICE_KEY=$JARVIS_DEVICE_KEY fehlt"
    ARGS+=("/etc/jarvis/device.key=$JARVIS_DEVICE_KEY@600")
    sagen "device.key  vorab gekoppelt ($(cut -c1-8 "${JARVIS_DEVICE_KEY%.key}.pub" 2>/dev/null)...)"
fi
if [ -n "${JARVIS_ENROLL_TOKEN:-}" ]; then
    [ -s "$JARVIS_ENROLL_TOKEN" ] || fehler "JARVIS_ENROLL_TOKEN=$JARVIS_ENROLL_TOKEN missing"
    ARGS+=("/etc/jarvis/enroll.token=$JARVIS_ENROLL_TOKEN@600")
    sagen "enroll.token  devices enroll themselves with a fresh key"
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
if preset_has xremote && [ ! -s "${XR_DIR:-/root/jarvis/data/orientos-xremote/system}/freeviewer-host" ]; then
    echo "== NOTE: xremote host binary missing -- package xremote is not preinstalled" >&2
    PRESET_PACKAGES=$(echo " $PRESET_PACKAGES " | sed 's/ xremote / /')
fi
PRESET_REQUIRED=""
if [ -n "$(echo $PRESET_PACKAGES)" ]; then
    bash tools/usbimg/preinstall.sh "$OUT/preinstall-root" "$OUT" $PRESET_PACKAGES > "$OUT/preinstall.log" 2>&1 \
        || { tail -5 "$OUT/preinstall.log" >&2; fehler "preinstalling $PRESET_PACKAGES failed"; }
    while read -r z; do ARGS+=("$z"); done < <(python3 tools/xremote/mkfsargs.py "$OUT/preinstall-root")
    for preset_ in $PRESET_PACKAGES; do PRESET_REQUIRED="$PRESET_REQUIRED /apps/$preset_.osp/INFO"; done
    PRESET_REQUIRED="$PRESET_REQUIRED /system/AKTUELL"
    sagen "packages    preinstalled: $(echo $PRESET_PACKAGES)"
fi
# W-IMG2 (r921): JARVIS Mini + the global hotkey helper. Personal stick only (the box needs the chat server).
#   /bin/hotkeyd   started by the desktop autostart line `hotkey` (only when /etc/hotkeys.conf exists)
#   /apps/jarvismini.osp/start  the program lives inside the bundle, so removing the app removes it; started hidden at login by the
#                    autostart line `jmini` (/etc/wmplug.conf: prog=/apps/jarvismini.osp/start);
#                    --as-app labels it app:jarvismini and drops to uid 1000, so /etc/apprights.conf is REALLY checked
#   Ctrl+Alt+J -> hotkeyd -> bus action jarvismini.toggle -> the box shows / hides
{ cat etc/wmplug.conf; printf 'screenreader rights=0x001 prog=/bin/screenreader\n'; } > "$OUT/wmplug.conf"
printf 'hotkey\nscreenreader serve\n' > "$OUT/wmplug.autostart"
: > "$OUT/autostart.conf"
printf 'ctrl+alt+n screenreader.toggle\n' > "$OUT/hotkeys.conf"
printf 'screenreader hotkey\n' > "$OUT/apprights.conf"
printf 'autostart=0\nenabled=0\n' > "$OUT/screenreader.conf"
if preset_has jarvismini; then
    # W-MINI2: link mode (no "ip port" line): the Mini talks to /bin/jmlink, which reaches the real server over TLS
    printf 'server jarvis.fleitec.com\n' > "$OUT/jarvismini.conf"
    printf 'jarvismini window.float,hotkey,net\n' >> "$OUT/apprights.conf"
    printf '\n# W-IMG2: JARVIS Mini, started hidden at login (not a plugin: only the name -> prog= mapping is used)\n' >> "$OUT/wmplug.conf"
    printf 'jmini rights=0x001 prog=/apps/jarvismini.osp/start\n' >> "$OUT/wmplug.conf"
    JM_AUTOSTART='jmini --hidden --as-app'
    [ "${HP_STICK:-0}" = 1 ] && [ "${JM_HIDDEN:-0}" != 1 ] && JM_AUTOSTART='jmini --as-app'
    printf '%s\n' "$JM_AUTOSTART" >> "$OUT/wmplug.autostart"
    { cat etc/hotkeys.conf; cat "$OUT/hotkeys.conf"; } > "$OUT/hotkeys.all" && mv "$OUT/hotkeys.all" "$OUT/hotkeys.conf"
    ARGS+=("/etc/jarvismini.conf=$OUT/jarvismini.conf@0644"
           "/etc/actions.d/jarvismini.actions=etc/actions.d/jarvismini.actions@0644")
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
LICENSE_PROFILE=$IMAGE_PROFILE
# Test and universal images are never published, so personal-scope (not redistributable) components are allowed.
{ [ "$UNIVERSAL" = 1 ] || [ "$IMAGE_PROFILE" = test ]; } && LICENSE_PROFILE=personal
python3 -I tools/licenses/notices.py image "$LICENSE_PROFILE" "$OUT/licenses" "$OUT/licenses.in" \
    || fehler "image contains a file without a licence entry (licenses/registry.txt)"
mapfile -t LICENSE_SPECS < "$OUT/licenses/specs.txt"
ARGS+=("${LICENSE_SPECS[@]}")
# Foreign files for a local probe (tools/appdesktop): they carry no licence entry, so only an image that is never
# published may take them.
if [ -n "${USBIMG_PROBE_SPECFILE:-}" ]; then
    [ "$IMAGE_PROFILE" = test ] || fehler "USBIMG_PROBE_SPECFILE is only allowed with IMAGE_PROFILE=test"
    mapfile -t PROBE_LINES < "$USBIMG_PROBE_SPECFILE"
    ARGS+=("${PROBE_LINES[@]}")
fi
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
/etc/schemas/day /etc/schemas/night /etc/themes/tageslicht.theme \
/bin/desktop /bin/taskbar /bin/netview /bin/explorer /boot/osum.mb \
/bin/ota /bin/fetch /bin/crashd /bin/eapd /bin/pulsed /bin/host /bin/dhcp /bin/netd /bin/log /bin/jsig /bin/ipprint /bin/printd \
/bin/pollbr /etc/ota.conf \
/system/FASSUNG /system/SCHLUESSELGEN \
/apps/explorer.osp/start /apps/editor.osp/start /apps/terminal.osp/start \
/bin/nedit /apps/editor.osp/INFO \
/bin/trashbin /apps/trashbin.osp/start /apps/trashbin.osp/INFO \
/usr/share/appreg/trashbin/symbol /etc/trash.conf \
/usr/share/appreg/edit/alias /apps/launcher.osp/start /apps/settings.osp/start \
/apps/settings.osp/INFO /usr/share/appreg/settings/symbol \
/bin/taskmgr /apps/taskmgr.osp/start /apps/taskmgr.osp/INFO \
/usr/share/appreg/taskmgr/symbol \
/bin/shutdown /bin/power /bin/firnc /bin/fas /beispiel/hallo.fi \
/bin/installer /apps/installer.osp/start /apps/installer.osp/INFO \
/usr/share/appreg/installer/symbol \
/bin/init /etc/inittab /etc/ziel \
/bin/orientbus /bin/act /bin/settingsd /etc/orientbus/policy \
/etc/settings.schema /etc/actions.d/settings.actions \
/bin/axd /bin/sysextd /etc/actions.d/a11y.actions /etc/actions.d/sysext.actions /etc/actions.d/screenreader.actions /etc/screenreader.conf \
/bin/pdfview /apps/pdfview.osp/start /apps/pdfview.osp/INFO /usr/share/appreg/pdfview/symbol \
/bin/open /etc/handlers.conf \
/bin/store /bin/stored /bin/mediad /etc/actions.d/store.actions /etc/actions.d/media.actions /etc/store.conf /etc/hosts \
/apps/store.osp/start /apps/store.osp/INFO /usr/share/appreg/store/symbol \
/bin/certus /apps/certus.osp/start /apps/certus.osp/INFO /usr/share/appreg/certus/symbol \
/bin/sysinfo /bin/hwinv /bin/privacy /bin/welcome /bin/elevate /bin/msgbox /apps/welcome.osp/start /apps/welcome.osp/INFO /bin/runbox /apps/run.osp/start /apps/run.osp/INFO /usr/share/appreg/run/symbol /bin/osk /apps/osk.osp/start /apps/osk.osp/INFO /usr/share/appreg/osk/symbol /bin/charmap /bin/deskicons /apps/charmap.osp/start /apps/charmap.osp/INFO /usr/share/appreg/charmap/symbol /bin/devmgr /apps/devmgr.osp/start /apps/devmgr.osp/INFO /usr/share/appreg/devmgr/symbol /bin/vplay /apps/vplay.osp/start /apps/vplay.osp/INFO /usr/share/appreg/vplay/symbol /bin/xclip /bin/cliphist /apps/cliphist.osp/start /apps/cliphist.osp/INFO /usr/share/appreg/cliphist/symbol /bin/snip /apps/snip.osp/start /apps/snip.osp/INFO /usr/share/appreg/snip/symbol \
/users/$KONTO/ /users/$KONTO/config/"
[ -f "$OUT/autologin" ] && PFLICHT="$PFLICHT /etc/autologin"
PFLICHT="$PFLICHT $PRESET_REQUIRED /bin/dialogd /bin/zenity /bin/portald /bin/vaultd /bin/vaultctl /bin/vaultprompt /bin/vaultui /apps/vault.osp/start /apps/vault.osp/INFO /usr/share/appreg/vault/symbol /bin/wlanpersist /bin/wmplug /bin/hotkeyd /etc/wmplug.conf /etc/wmplug.autostart /etc/hotkeys.conf /etc/apprights.conf /bin/apprights /bin/foreigninst"
[ "$DEVTOOLS" = 1 ] && [ "$IMAGE_PROFILE" = test ] && PFLICHT="$PFLICHT /bin/bench /apps/widgets.osp/start"
preset_has jarvismini && PFLICHT="$PFLICHT /apps/jarvismini.osp/start /etc/jarvismini.conf /etc/actions.d/jarvismini.actions /bin/jmlink"
preset_has jarvisd && PFLICHT="$PFLICHT /apps/jarvisd.osp/bin/jarvisd /apps/jarvisd.osp/bin/jarvisctl /apps/jarvisd.osp/bin/bridgegui /apps/jarvisd.osp/start /apps/jarvisd.osp/INITTAB /etc/jarvis/permissions.conf"
PFLICHT="$PFLICHT /etc/drvstore.conf"
if tiers_allows_compat && [ -n "$COMPAT_PACKAGES" ] && [ -d "$COMPAT_PACKAGES" ]; then
    for pkg in "$COMPAT_PACKAGES"/*/; do
        [ -f "$pkg/driver.inf" ] && PFLICHT="$PFLICHT /lib/drivers/$(basename "$pkg")/driver.inf"
    done
fi
[ "$SOCIAL" = 1 ] && PFLICHT="$PFLICHT /bin/social /bin/soclocal /bin/melder /bin/freunde /bin/partyrun /bin/socfleitec /apps/social.prog/ACTIONS /apps/social.prog/SETTINGS /etc/social/providers /etc/social/fleitec.conf /etc/social/games.tsv"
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
# the finished file system: only root, no bridge, no package or debug files.
if [ "$IMAGE_PROFILE" = public ]; then
    python3 tools/usbimg/pubcheck.py $([ "$UNIVERSAL" = 1 ] && echo --universal) "$OUT/root.img" \
        || fehler "the public image contains personal, bridge or debug files -- aborted"
    sagen "public check: root only, no bridge, no package or debug files"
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

# ================================================== 6. boot menu
#
# The menu itself is written before the root image (tools/usbimg/bootmenu.sh) because the
# installer copies /boot/osboot.cfg onto the target disk.
BOOTREG_EFI=""
if [ -z "${OSUM_NO_BOOTREG:-}" ] && [ -f tools/bootreg/build.sh ]; then
    bash tools/bootreg/build.sh "$OUT/bootreg" > "$OUT/bootreg.log" 2>&1 \
        || { cat "$OUT/bootreg.log" >&2; fehler "bootreg.efi could not be built"; }
    BOOTREG_EFI="$OUT/bootreg/bootreg.efi"
    [ -s "$BOOTREG_EFI" ] || fehler "bootreg.efi is missing after the build"
    python3 -I tools/brand/bootreg_cfg.py "$BRAND_SLUG" "$BRAND_PRODUCT" "$OUT/bootreg.cfg" \
        || fehler "bootreg.cfg could not be written"
else
    sagen "bootreg     skipped (no tools/bootreg/build.sh or OSUM_NO_BOOTREG set): the stick has no register entry"
fi
sagen "menu        $(grep -c '^entry ' "$OUT/osboot.cfg") entries"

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
if [ "${ROOT_GZ_DISABLE:-0}" != 1 ] && command -v gzip > /dev/null; then
    gzip -9 -n -c "$OUT/root.img" > "$OUT/root.img.gz" || fehler "gzip root.img"
    ROOT_GZ=1
fi
ROOT_RAW_ON_ESP=1
[ "$ROOT_GZ" = 1 ] && [ "${ROOT_FROM_PART:-1}" = 1 ] && [ "${ROOT_RAW_ON_ESP_FORCE:-0}" != 1 ] && ROOT_RAW_ON_ESP=0
KERNEL_GZ=0
if [ "${KERNEL_GZ_ENABLE:-0}" = 1 ] && command -v gzip > /dev/null; then
    KERNEL_GZ=1
fi
ESP_BYTES=0
[ "$KERNEL_GZ" = 1 ] && ESP_BYTES=$(stat -c%s "$OUT/osum.mb")
ESP_FILES=("$BOOT_LOADER_EFI" "$OUT/osum.mb")
[ "$ROOT_RAW_ON_ESP" = 1 ] && ESP_FILES+=("$OUT/root.img")
for esp_file in "${ESP_FILES[@]}" \
                "$OUT/root.img.gz" "$OUT/osboot.logo" "$OUT/osboot.cfg" "${BOOTREG_EFI:-}"; do
    [ -f "$esp_file" ] && ESP_BYTES=$(( ESP_BYTES + $(stat -c%s "$esp_file") ))
done
ESP_MIN_CLUSTERS=66000
ESP_NEED=$(( (ESP_BYTES * 105 / 100 + 1048575) / 1048576 + 4 + ESP_HEADROOM_MIB ))
[ "$ESP_NEED" -gt "$ESP_MIB" ] && ESP_MIB=$ESP_NEED
FS_MIB=$(( ( $(stat -c%s "$OUT/root.img") + 1048575 ) / 1048576 ))
PART_MIB=$FS_MIB
[ "$ROOT_PART_MIB" -gt "$PART_MIB" ] && PART_MIB=$ROOT_PART_MIB
GES_MIB=$(( ESP_MIB + PART_MIB + 2 ))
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
mcopy -i "$OUT/esp.img" "$OUT/osboot.cfg" ::/osboot.cfg || fehler "mcopy osboot.cfg"
mcopy -i "$OUT/esp.img" "$OUT/osboot.logo" ::/osboot.logo || fehler "mcopy osboot.logo"
if [ -n "$BOOTREG_EFI" ]; then
    mcopy -i "$OUT/esp.img" "$BOOTREG_EFI" ::/EFI/BOOT/bootreg.efi || fehler "mcopy bootreg.efi"
    mcopy -i "$OUT/esp.img" "$OUT/bootreg.cfg" ::/EFI/BOOT/bootreg.cfg || fehler "mcopy bootreg.cfg"
fi
kernel_publish "$OUT/esp.img" "$OUT/osum.mb" "$KERNEL_GZ" || fehler "kernel_publish"
[ "$ROOT_RAW_ON_ESP" = 1 ] && { mcopy -i "$OUT/esp.img" "$OUT/root.img" ::/root.img || fehler "mcopy wurzel"; }
[ "$ROOT_GZ" = 1 ] && { mcopy -i "$OUT/esp.img" "$OUT/root.img.gz" ::/root.img.gz || fehler "mcopy root.img.gz"; }

dd if="$OUT/esp.img" of="$IMG" bs=512 seek="$P1_ANF" conv=notrunc status=none
dd if="$OUT/root.img" of="$IMG" bs=512 seek="$P2_ANF" conv=notrunc status=none

python3 tools/bootloader/biosinstall.py "$IMG" "$OUT/osboot-bios/osboot-stage0.bin" "$OUT/osboot-bios/osboot-stage2.bin" \
    >> "$OUT/osboot-bios.log" 2>&1 \
    || { cat "$OUT/osboot-bios.log" >&2; fehler "osboot bios install failed"; }

ln -sf "$(basename "$IMG")" "$IMG_ALT"

sagen "abbild      $IMG"
sagen "            (alter Name als Verweis: $IMG_ALT)"
sagen "            $(stat -c%s "$IMG") Oktette (${GES_MIB} MiB), $PARTTAB, EFI ${ESP_MIB} MiB + Wurzel ${FS_MIB} MiB (Partition ${PART_MIB} MiB)"
sagen "            auf den Stick:  sudo dd if=$IMG of=/dev/sdX bs=4M conv=fsync status=progress"
exit 0
# A-002 (24.09.2026): `initsh`. Since RUNDE K13 the kernel starts
# /sbin/init when the image has one, and init reads `/etc/ziel` = grafik
# from this image. Without `gfx` there is no graphics, init finds no
# service, and shuts the machine down -- this entry gave NO command line
# ("init: target=grafik", "init: herunterfahren", measured in
# tools/stick/run.sh). `initsh` is the kernel's own word for "the shell is
# the first process"; the same holds for the `netlauf` entry below.
