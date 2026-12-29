#!/usr/bin/env bash
#
set -uo pipefail
cd "$(dirname "$0")/.."
ROOT=$(pwd)

AUS=${1:-}
if [[ -z $AUS ]]; then
    sed -n '2,20p' "$0"
    exit 1
fi
shift

STUFE=0
. "$(dirname "${BASH_SOURCE[0]}")/lib/kernelbase.sh"
KERNEL_BASE=${OSUM_KERNEL_BASE-$OSUM_PRODUCT_KERNEL_BASE}
OHNE_PS2M=0
OHNE_BRUECKE=0
SYMBOLE=on

# --------------------------------------------------- die Baukonfiguration
#
GUI=on
TUNNEL=on
if [[ -f tools/config ]]; then
    while IFS='=' read -r k v; do
        k=${k%%#*}; k=${k// /}; v=${v%%#*}; v=${v// /}
        [[ -z $k ]] && continue
        case "$k" in
            gui) GUI=$v ;;
            tunnel) TUNNEL=$v ;;
        esac
    done < tools/config
fi
[[ -n ${OSUM_GUI:-} ]] && GUI=$OSUM_GUI
[[ -n ${OSUM_TUNNEL:-} ]] && TUNNEL=$OSUM_TUNNEL
MODULE_KEYS=${MODULE_KEYS:-}
# test: trusts the published development key and honours drvstore testmode=1 (gates).
# release: trusts only keys.release (r1423/r1424); transition: release + old dev key, no
# testmode (device rollout step). --product defaults to release.
KEY_PROFILE=${OSUM_KEY_PROFILE:-}
BAN_FLOOR=${BAN_FLOOR:-}
OHNE_EXT4=0
OHNE_NTFS=0
TESTBED=off
BOOTTESTS=${OSUM_BOOTTESTS:-on}
[[ -n ${OSUM_TESTBED:-} ]] && TESTBED=$OSUM_TESTBED
[[ -n ${OSUM_EXT4:-} ]] && [[ $OSUM_EXT4 == off ]] && OHNE_EXT4=1
[[ -n ${OSUM_NTFS:-} ]] && [[ $OSUM_NTFS == off ]] && OHNE_NTFS=1

while [[ $# -gt 0 ]]; do
    case "$1" in
        --ohne-tunnel) TUNNEL=off; shift ;;
        --ohne-ext4) OHNE_EXT4=1; shift ;;
        --ohne-ntfs) OHNE_NTFS=1; shift ;;
        --ohne-fremdfs) OHNE_EXT4=1; OHNE_NTFS=1; shift ;;
        --ohne-ps2m) OHNE_PS2M=1; shift ;;
        --module-keys) MODULE_KEYS=$2; shift 2 ;;
        --key-profile) KEY_PROFILE=$2; shift 2 ;;
        --ban-floor) BAN_FLOOR=$2; shift 2 ;;
        --ohne-bruecke) OHNE_BRUECKE=1; shift ;;
        --ohne-symbole) SYMBOLE=off; shift ;;
        --testbed) TESTBED=on; shift ;;
        --gui) GUI=$2; shift 2 ;;
        --stufe) STUFE=$2; shift 2 ;;
        --base) KERNEL_BASE=$2; shift 2 ;;
        --product) KERNEL_BASE=$OSUM_PRODUCT_KERNEL_BASE; PRODUCT=1; shift ;;
        --standard-base) KERNEL_BASE=""; shift ;;
        *) echo "unbekannte Option: $1" >&2; exit 1 ;;
    esac
done
case "$KERNEL_BASE" in ""|0x*[0-9a-fA-F]) ;; *) echo "--base takes a hex address like 0x1600000, not '$KERNEL_BASE'" >&2; exit 1 ;; esac
[[ -n $KEY_PROFILE ]] || KEY_PROFILE=$([[ ${PRODUCT:-0} == 1 ]] && echo release || echo test)
case "$KEY_PROFILE" in test|transition|release) ;; *) echo "--key-profile takes test, transition or release, not '$KEY_PROFILE'" >&2; exit 1 ;; esac
case "$GUI" in on|off) ;; *) echo "--gui takes on or off, not '$GUI'" >&2; exit 1 ;; esac
case "$TESTBED" in on|off) ;; *) echo "testbed takes on or off, not '$TESTBED'" >&2; exit 1 ;; esac
case "$TUNNEL" in on|off) ;; *) echo "tunnel takes on or off, not '$TUNNEL'" >&2; exit 1 ;; esac
OHNE_TUNNEL=0
[[ $TUNNEL == off ]] && OHNE_TUNNEL=1

. "$ROOT/tools/lib/firnenv.sh"
export FIRNLIB="${KERNEL_FIRNLIB:-$ROOT/lib}"
firnenv_need_firnc1

if [[ $STUFE == 0 ]]; then
    FIRNC=$FIRNC0
else
    FIRNC=$FIRNC1
fi
[[ -x $FIRNC ]] || { echo "compiler missing: $FIRNC" >&2; exit 1; }
# Firn's own default is dev-fast: no inlining, no load elimination. release-safe keeps every overflow and bounds check.
# No vectorizer: the kernel does not save the xmm registers of the program it interrupts.
# firnc1 (stage 1) has a single level.
KERNEL_OPT=()
[[ $STUFE == 0 ]] && read -ra KERNEL_OPT <<< "${OSUM_KERNEL_OPT:---opt-level=release-safe --no-pass=vectorize}"

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

for f in boot isr switch smp hv; do
    as --64 -o "$TMP/$f.o" "kernel/arch/x86_64/$f.s" || exit 1
done

. "$(dirname "$0")/kernel/buildcache.sh"
snapshot_kernel() {
    local attempt before after
    for attempt in 1 2 3 4 5; do
        rm -rf "$TMP/kernel"
        before=$(bc_tree_hash kernel)
        cp -a kernel "$TMP/kernel" || return 1
        after=$(bc_tree_hash kernel)
        [[ $before == "$after" ]] && return 0
        sleep 1
    done
    echo "build: the kernel tree kept changing during the snapshot" >&2
    return 1
}
snapshot_kernel || exit 1

FASSUNG_HASH=${OSUM_BUILD_HASH:-$(git rev-parse --short=8 HEAD 2>/dev/null || echo "unbekant")}
FASSUNG_HASH=${FASSUNG_HASH:0:8}
if [[ -z ${OSUM_BUILD_HASH:-} ]] && git status --porcelain 2>/dev/null | grep -q .; then
    FASSUNG_HASH="${FASSUNG_HASH:0:7}+"
fi
STAMP_HASH_PLACEHOLDER=HASHSTMP
STAMP_IMAGE_PLACEHOLDER=IMAGEID.PLACEHOLDER.STAMP
REAL_IMAGE_ID=${IMAGE_ID:-dev}
#
python3 "$(dirname "$0")/brand-apply.py" "$TMP" \
    "$(dirname "$0")/../editions/standard.conf" "$STAMP_HASH_PLACEHOLDER" "$STAMP_IMAGE_PLACEHOLDER" || {
    echo "the brand was NOT inserted -- build aborted" >&2
    exit 1; }
VERSIONDATEI=$(find "$TMP/kernel" -path "$TMP/kernel/user" -prune -o \
    -path "$TMP/kernel/app" -prune -o -name version.fi -type f -print | head -1)
[[ -n $VERSIONDATEI ]] || { echo "version.fi not found" >&2; exit 1; }
grep -q " $STAMP_HASH_PLACEHOLDER" "$VERSIONDATEI" || {
    echo "the version number was NOT inserted -- build aborted" >&2
    exit 1; }
BRANDDATEI=$(find "$TMP/kernel" -path "$TMP/kernel/user" -prune -o \
    -path "$TMP/kernel/app" -prune -o -name brand.fi -type f -print | head -1)
[[ -n $BRANDDATEI ]] || { echo "brand.fi not found" >&2; exit 1; }
if grep -qE 'static mut s_[a-z]+: \[u8; [0-9]+\] = "[^"]*\?' \
        "$BRANDDATEI"; then
    echo "in brand.fi a placeholder is still left -- aborted" >&2
    exit 1
fi
#
ersetze() { # $1 = Stummel ohne .fi, $2 = Ziel ohne .fi
    local stummel ziel
    stummel=$(find "$TMP/kernel" -name "$1.fi" -type f | head -1)
    ziel=$(find "$TMP/kernel" -name "$2.fi" -type f | head -1)
    [[ -n $stummel ]] || { echo "Bau: $1.fi not found" >&2; return 1; }
    [[ -n $ziel    ]] || { echo "Bau: $2.fi not found" >&2; return 1; }
    cp -f "$stummel" "$ziel" || return 1
}
weg() { # $1 = Name ohne .fi
    local p
    p=$(find "$TMP/kernel" -name "$1.fi" -type f)
    [[ -n $p ]] && rm -f $p
    return 0
}

if [[ $OHNE_BRUECKE == 1 ]]; then
    ersetze tip-off tip || exit 1
fi
weg tip-off

if [[ $OHNE_TUNNEL == 1 ]]; then
    ersetze wg-off wg || exit 1
fi
weg wg-off

if [[ $OHNE_EXT4 == 1 ]]; then
    ersetze ext4-off ext4 || exit 1
    ersetze ext4w-off ext4w || exit 1
fi
weg ext4-off
weg ext4w-off
if [[ $OHNE_NTFS == 1 ]]; then
    ersetze ntfs-off ntfs || exit 1
fi
weg ntfs-off

if [[ $TESTBED == off ]]; then
    ersetze bedwire-off bedwire || exit 1
    find "$TMP/kernel/drv/net/wlan/testbed" -type f -name '*.fi' ! -name bedwire.fi -delete
fi
weg bedwire-off

BOOTTEST_MODULES="testsched testproc testasync testvec testbus r3dtest vtest ebpftest"
for m in $BOOTTEST_MODULES; do
    [[ $BOOTTESTS == off ]] && { ersetze "$m-stub" "$m" || exit 1; }
    weg "$m-stub"
done

GFX_DATEIEN="wm wig tile ansi kgui kgbase kgdisp kgsvc kgwm kgrun kgstage sysgui dispsave beam shot"
if [[ $GUI == off ]]; then
    for f in $GFX_DATEIEN; do
        #
        TREFFER=$(find "$TMP/kernel" -name "$f.fi" -type f -not -path "*/user/*")
        if [[ -z $TREFFER ]]; then
            echo "SERVERBUILD-WARNUNG: '$f.fi' steht in GFX_DATEIEN," \
                 "liegt aber nicht im Kernbaum -- hier wird NICHTS" \
                 "geloescht. Entweder ist der Name veraltet, oder die" \
                 "Datei wurde verschoben." >&2
        fi
        rm -f $TREFFER
    done
    GFXZIEL=$(find "$TMP/kernel" -name "gfx.fi" -type f | head -1)
    [[ -n $GFXZIEL ]] || { echo "SERVERBUILD: gfx.fi not found" >&2; exit 1; }
    ersetze gfx-off gfx || exit 1
    ersetze fb-off fb || exit 1
    ersetze slotattach-off slotattach || exit 1
    ersetze sysguiwire-off sysguiwire || exit 1
    ersetze kguiwire-off kguiwire || exit 1
    ersetze inputwire-aus inputwire || exit 1
fi
weg gfx-off
weg fb-off
weg slotattach-off
weg sysguiwire-off
weg kguiwire-off
weg inputwire-aus

if [[ $OHNE_PS2M == 1 ]]; then
    if [[ $GUI == off ]]; then
        echo "--without-ps2m and --gui off together make no sense: without GUI ps2m.fi is not in the tree anyway" >&2
        exit 1
    fi
    ersetze ps2m-aus ps2m || exit 1
fi
weg ps2m-aus
KDIR="$TMP/kernel"
. tools/lib/keyprofile.sh
if [[ -n $MODULE_KEYS || -n $BAN_FLOOR || $KEY_PROFILE != test ]]; then
    keyprofile_lib "$KEY_PROFILE" lib "$TMP" ${MODULE_KEYS:+--keys "$MODULE_KEYS"} ${BAN_FLOOR:+--floor "$BAN_FLOOR"} || exit 1
fi
echo "module key profile: $KEY_PROFILE"

KMAIN=$(find "$KDIR" -name kmain.fi -type f | head -1)
UPROG=$(find "$KDIR" -name uprog.fi -type f | head -1)
[[ -n $KMAIN ]] || { echo "kmain.fi not found" >&2; exit 1; }
[[ -n $UPROG ]] || { echo "uprog.fi not found" >&2; exit 1; }
# ACCEL phase 1 (B-01/B-02): the two compiles go through a content-addressed cache and run in
# parallel (they are independent; before: 2 x serial).  Compile with cwd = the kernel copy and
# relative root paths, so the objects do not contain the random mktemp name (reproducible).
# Details, env switches (OSUM_BUILD_CACHE=off) and the proof: tools/kernel/buildcache.sh, docs/DEVLOOP.md.
BC_KEY=$(bc_common_key "$FIRNC" "$TMP" "$STUFE" "${KERNEL_OPT[@]}")
EXT4_STATE=$([[ $OHNE_EXT4 == 1 ]] && echo off || echo on)
NTFS_STATE=$([[ $OHNE_NTFS == 1 ]] && echo off || echo on)
echo "build: key=${BC_KEY:0:12} ext4=$EXT4_STATE ntfs=$NTFS_STATE" >&2
bc_compile "$FIRNC" "$TMP" "$BC_KEY" "${KMAIN#$TMP/}" "$TMP/k.o" "${KERNEL_OPT[@]}" &
BC_P1=$!
bc_compile "$FIRNC" "$TMP" "$BC_KEY" "${UPROG#$TMP/}" "$TMP/uprog.o" "${KERNEL_OPT[@]}" &
BC_P2=$!
BC_RC=0
wait "$BC_P1" || BC_RC=1
wait "$BC_P2" || BC_RC=1
[[ $BC_RC == 0 ]] || { echo "Firn compile failed" >&2; exit 1; }
for stamp_obj in "$TMP/k.o" "$TMP/uprog.o"; do
    python3 "$(dirname "$0")/kernel/stampobj.py" "$stamp_obj" "$VERSIONDATEI" \
        "$STAMP_HASH_PLACEHOLDER" "$FASSUNG_HASH" "$STAMP_IMAGE_PLACEHOLDER" "$REAL_IMAGE_ID" >&2 \
        || { echo "stamping the version into ${stamp_obj##*/} failed" >&2; exit 1; }
done

# firnc0 stellt jedem Symbol `_F0.` voran, firnc1 `_F1.`
# (docs/SELF_HOSTING.md im Firn-Repo).
P="_F${STUFE}."

# The ring 3 program sits in the same image. Only its entry point stays visible, so both may use the same library module.
objcopy --keep-global-symbol="${P}u_enter" "$TMP/uprog.o" || exit 1

# ==================================================== RUNDE PROTOKOLL
# ZWEIMAL BINDEN, UND DANACH NACHRECHNEN.
#
binde() { # $1 = osym-Objekt, $2 = Ausgabe
    local script=kernel/kernel.ld
    if [[ -n $KERNEL_BASE ]]; then
        script="$TMP/kernel-base.ld"
        sed "s/^    \. = 1M;/    . = $KERNEL_BASE;/" kernel/kernel.ld > "$script"
    fi
    ld -n -T "$script" \
        --defsym=KERNEL_MAIN="${P}kernel_main" \
        --defsym=KERNEL_TRAP="${P}trap__entry" \
        --defsym=KERNEL_SYSCALL="${P}sys__entry" \
        --defsym=KERNEL_TASK_MAIN="${P}tasks__main" \
        --defsym=KERNEL_USER_START="${P}proccopy__user_start" \
        --defsym=KERNEL_AP_MAIN="${P}smp__ap_main" \
        --defsym=USER_MAIN="${P}u_enter" \
        -o "$2" "$TMP/boot.o" "$TMP/isr.o" "$TMP/switch.o" \
        "$TMP/smp.o" "$TMP/hv.o" "$TMP/k.o" "$TMP/uprog.o" $1 \
        2> >(grep -vE 'GNU-stack|deprecated|LOAD segment with RWX' >&2)
}

binde "" "$TMP/osum.elf" || exit 1

if [[ $SYMBOLE == on ]]; then
    nm -n "$TMP/osum.elf" | awk '$2=="T"||$2=="t"' > "$TMP/sym1.txt"
    python3 "$(dirname "$0")/kernel/symtab.py" "$TMP/osum.elf" \
        "$TMP/osym2.s" || { echo "symtab.py failed" >&2; exit 1; }
    as --64 -o "$TMP/osym2.o" "$TMP/osym2.s" || exit 1
    binde "$TMP/osym2.o" "$TMP/osum2.elf" || exit 1
    nm -n "$TMP/osum2.elf" | awk '$2=="T"||$2=="t"' > "$TMP/sym2.txt"
    if ! cmp -s "$TMP/sym1.txt" "$TMP/sym2.txt"; then
        echo "PROTOCOL: the second link pass has function addresses" \
             "verschoben -- die Symboltabelle waere falsch. Bau abgebrochen." >&2
        diff "$TMP/sym1.txt" "$TMP/sym2.txt" | head -5 >&2
        exit 1
    fi
    mv -f "$TMP/osum2.elf" "$TMP/osum.elf"
fi

# The boot loaders on installed devices put their buffers at 64 MiB and refuse a kernel that reaches into them: such an
# update would not start. Only the product kernel has to fit; QEMU loads the others itself.
if [[ $STUFE == 0 && $KERNEL_BASE == "$OSUM_PRODUCT_KERNEL_BASE" ]]; then
    KERNEL_END=$((16#$(nm "$TMP/osum.elf" | awk '$3 == "kernel_end" {print $1}')))
    ((KERNEL_END <= 0x4000000)) || { echo "kernel ends at $KERNEL_END, above 64 MiB: installed boot loaders cannot start it" >&2; exit 1; }
fi

mkdir -p "$(dirname "$AUS")"
cp -f "$TMP/osum.elf" "$AUS.elf"
if [[ ${PRODUCT:-0} == 1 ]]; then
    bash tools/kernel/pack.sh "$AUS.elf" "$AUS" || exit 1
else
    objcopy -O elf32-i386 --strip-all "$TMP/osum.elf" "$AUS" || exit 1
fi
echo "$AUS ($(stat -c%s "$AUS") bytes, level $STUFE, gui=$GUI, tunnel=$TUNNEL, ps2m=$([[ $OHNE_PS2M == 1 ]] && echo module || echo builtin), symbols=$SYMBOLE, ext4=$([[ $OHNE_EXT4 == 1 ]] && echo off || echo on), ntfs=$([[ $OHNE_NTFS == 1 ]] && echo off || echo on), testbed=$TESTBED, boottests=$BOOTTESTS)"
