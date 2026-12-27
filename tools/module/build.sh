#!/usr/bin/env bash
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)

OUT=${1:-}
if [[ -z $OUT ]]; then
    echo "usage: tools/module/build.sh <out.omod> [--source FILE.fi] [--libdir DIR]... [--stage 0|1] [mkomod.py build options]" >&2
    exit 1
fi
shift

STAGE=0
SOURCE=module/ps2mouse.fi
MKARGS=()
LIBDIRS=()
while [[ $# -gt 0 ]]; do
    case "$1" in
        --stage) STAGE=$2; shift 2 ;;
        --source) SOURCE=$2; shift 2 ;;
        --libdir) LIBDIRS+=("$2"); shift 2 ;;
        *) MKARGS+=("$1"); shift ;;
    esac
done

. "$ROOT/tools/lib/firnenv.sh"
firnenv_need_firnc1
if [[ $STAGE == 0 ]]; then
    FIRNC=$FIRN_TOOLCHAIN/bin/firnc
else
    FIRNC=$FIRNC1
fi
[[ -x $FIRNC ]] || { echo "compiler missing: $FIRNC" >&2; exit 1; }

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/k/arch"

SOURCE_DIR=$(dirname "$SOURCE")
if [[ $SOURCE_DIR != module && $SOURCE_DIR != module/store && $SOURCE_DIR != . ]]; then
    cp -f "$SOURCE_DIR"/*.fi "$TMP/k/" || exit 1
else
    cp -f "$SOURCE" "$TMP/k/" || exit 1
fi

# Shared library directories (lib/<name>) the module imports as <name>.<file>.
for L in "${LIBDIRS[@]}"; do
    mkdir -p "$TMP/k/$(basename "$L")" && cp -f "$L"/*.fi "$TMP/k/$(basename "$L")/" || exit 1
done

find_kernel_file() {
    local t; t=$(find kernel -name "$1" -type f -not -path '*/user/*' | head -1)
    [[ -n $t ]] || { echo "module/build.sh: $1 not in the kernel" >&2; return 1; }
    echo "$t"
}
mkdir -p "$TMP/k/lib" "$TMP/k/gfx" "$TMP/k/arch"
for f in ps2m.fi serial.fi modidx.fi; do
    cp -f "$(find_kernel_file $f)" "$TMP/k/$f" || exit 1
done
for f in kstate.fi errno.fi; do
    cp -f "$(find_kernel_file $f)" "$TMP/k/lib/$f" || exit 1
done
cp -a kernel/lib/modes "$TMP/k/lib/modes" || exit 1
cp -a kernel/lib/kstate "$TMP/k/lib/kstate" || exit 1
cp -f "$(find_kernel_file arch.fi)" "$(find_kernel_file machine.fi)" "$(find_kernel_file cpu.fi)" "$TMP/k/arch/" || exit 1
cp -f "$(find_kernel_file gfx-off.fi)" "$TMP/k/gfx/gfx.fi" || exit 1
# serial.fi answers a TLB shootdown while it waits for its lock.
mkdir -p "$TMP/k/sync" "$TMP/k/mm"
cp -f kernel/sync/tlbserve.fi "$TMP/k/sync/" && cp -f kernel/mm/tlbstat.fi "$TMP/k/mm/" || exit 1
mkdir -p "$TMP/k/drv/hid" "$TMP/k/fs"
for f in ptrcfg.fi tpcfg.fi inputclass.fi inevq.fi; do
    cp -f "$(find_kernel_file $f)" "$TMP/k/drv/hid/$f" || exit 1
done
cp -f "$(find_kernel_file fs-off.fi)" "$TMP/k/fs/fs.fi" || exit 1
mkdir -p "$TMP/k/drv/evdev"
cp -f "$(find_kernel_file evsrc-off.fi)" "$TMP/k/drv/evdev/evsrc.fi" || exit 1
mkdir -p "$TMP/k/bus"
cp -f "$(find_kernel_file drvnull.fi)" "$TMP/k/bus/drvnull.fi" || exit 1

BASENAME=$(basename "$SOURCE")
"$FIRNC" -o "$TMP/m.o" "$TMP/k/$BASENAME" || exit 1

UNDEF=$(readelf -sW "$TMP/m.o" | awk '$7=="UND" && $8!="" {print $8}' | sort -u)
echo "undefined symbols: $(echo $UNDEF | tr '\n' ' ')"

python3 tools/module/mkomod.py build "$TMP/m.o" "$OUT" "${MKARGS[@]}" || exit 1
