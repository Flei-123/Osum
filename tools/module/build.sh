#!/usr/bin/env bash
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)

AUS=${1:-}
if [[ -z $AUS ]]; then
    sed -n '2,12p' "$0"
    exit 1
fi
shift

STUFE=0
QUELLE=module/ps2mouse.fi
MKARGS=()
while [[ $# -gt 0 ]]; do
    case "$1" in
        --stufe) STUFE=$2; shift 2 ;;
        --source|--quelle) QUELLE=$2; shift 2 ;;
        *) MKARGS+=("$1"); shift ;;
    esac
done

. "$ROOT/tools/lib/firnenv.sh"
firnenv_need_firnc1
if [[ $STUFE == 0 ]]; then
    FIRNC=$FIRN_TOOLCHAIN/bin/firnc
else
    FIRNC=$FIRNC1
fi
[[ -x $FIRNC ]] || { echo "compiler missing: $FIRNC" >&2; exit 1; }

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/k/arch"

QDIR=$(dirname "$QUELLE")
if [[ $QDIR != module && $QDIR != module/store && $QDIR != . ]]; then
    cp -f "$QDIR"/*.fi "$TMP/k/" || exit 1
else
    cp -f "$QUELLE" "$TMP/k/" || exit 1
fi

such() {
    local t; t=$(find kernel -name "$1" -type f -not -path '*/user/*' | head -1)
    [[ -n $t ]] || { echo "module/build.sh: $1 not in the kernel" >&2; return 1; }
    echo "$t"
}
mkdir -p "$TMP/k/lib" "$TMP/k/gfx" "$TMP/k/arch"
for f in ps2m.fi serial.fi modidx.fi; do
    cp -f "$(such $f)" "$TMP/k/$f" || exit 1
done
for f in kstate.fi errno.fi; do
    cp -f "$(such $f)" "$TMP/k/lib/$f" || exit 1
done
cp -a kernel/lib/modes "$TMP/k/lib/modes" || exit 1
cp -a kernel/lib/kstate "$TMP/k/lib/kstate" || exit 1
cp -f "$(such arch.fi)" "$(such machine.fi)" "$(such cpu.fi)" "$TMP/k/arch/" || exit 1
cp -f "$(such gfx-off.fi)" "$TMP/k/gfx/gfx.fi" || exit 1
mkdir -p "$TMP/k/drv/hid" "$TMP/k/fs"
for f in ptrcfg.fi tpcfg.fi inputclass.fi; do
    cp -f "$(such $f)" "$TMP/k/drv/hid/$f" || exit 1
done
cp -f "$(such fs-off.fi)" "$TMP/k/fs/fs.fi" || exit 1
mkdir -p "$TMP/k/bus"
cp -f "$(such drvnull.fi)" "$TMP/k/bus/drvnull.fi" || exit 1

BASENAME=$(basename "$QUELLE")
"$FIRNC" -o "$TMP/m.o" "$TMP/k/$BASENAME" || exit 1

UNDEF=$(readelf -sW "$TMP/m.o" | awk '$7=="UND" && $8!="" {print $8}' | sort -u)
echo "undefinierte Symbole: $(echo $UNDEF | tr '\n' ' ')"

python3 tools/module/mkomod.py bauen "$TMP/m.o" "$AUS" "${MKARGS[@]}" || exit 1
