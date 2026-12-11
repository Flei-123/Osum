#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Builds the release-signed iGPU power packages for a live device:
#   amdpci          config snapshot of the sibling functions (audio, ACP, PSP), right pci-cfg only
#   amdprobe        read-only SMU/GFX probe of the iGPU
#   amdpwr-<name>   one write package per row of actions.tsv (explicit drvctl load only)
# usage: tools/amdprobe/build.sh <outdir> [igpu-match]   (default match: pci 1002:15e7, the Lenovo 21DL)
# Prints "<package>: undefined symbols: ..." per package; the gate compares them with the module API.
set -uo pipefail
cd "$(dirname "$0")/../.."

OUT=${1:-}
IGPU_MATCH=${2:-pci 1002:15e7}
if [[ -z $OUT ]]; then
    echo "usage: tools/amdprobe/build.sh <outdir> [igpu-match]" >&2
    exit 1
fi

# Devices trust the release key only (see tools/module/README.md); a dev-signed package is refused.
OSUM_MODULE_SEED=${OSUM_MODULE_SEED:-$(python3 tools/module/signkey.py seed release)}
export OSUM_MODULE_SEED

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$OUT"
LIB=module/store/amdlib

# build_pkg <name> <source.fi> <rights> <match>...
build_pkg() {
    local name=$1 source=$2 rights=$3
    shift 3
    local match_args=() m
    for m in "$@"; do match_args+=(--match "$m"); done
    bash tools/module/build.sh "$WORK/$name.omod" --source "$source" --libdir "$LIB" --name "$name" --abi 1 > "$WORK/$name.log" 2>&1 \
        || { cat "$WORK/$name.log" >&2; return 1; }
    echo "$name: $(grep '^undefined symbols' "$WORK/$name.log")"
    python3 tools/drvstore/mkpkg.py build "$OUT" --module "$WORK/$name.omod" --name "$name" --rights "$rights" "${match_args[@]}" > /dev/null || return 1
    python3 tools/drvstore/mkpkg.py check "$OUT/$name" > /dev/null || return 1
}

build_pkg amdpci module/store/amdpci.fi pci-cfg "pci 1002:1637" "pci 1022:15e2" "pci 1022:15df" || exit 1
build_pkg amdprobe module/store/amdprobe.fi pci-cfg,mmio "$IGPU_MATCH" || exit 1

# One source directory per action: main.fi + act.fi (a copy of the action file), so each package
# contains the messages of exactly one action.
tail -n +2 tools/amdprobe/actions.tsv | while IFS=$'\t' read -r action file _undo _desc; do
    src="$WORK/src/$action"
    mkdir -p "$src"
    cp module/store/amdpwr/main.fi "$src/main.fi"
    cp "module/store/amdpwr/$file" "$src/act.fi"
    build_pkg "amdpwr-$action" "$src/main.fi" pci-cfg,mmio "$IGPU_MATCH" || exit 1
done
