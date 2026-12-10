#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Install store packages into a staging root exactly like /bin/opk does on the device,
# so a preinstalled package can be removed again with `opk entfernen <name>`.
#
#   preinstall.sh <root-dir> <elf-dir> <package>...
#
# <elf-dir> holds the program ELFs build.sh compiled (<prog>.elf).
# OPK_KEEP_DIR=<dir> copies the built .opk files there (gates reinstall them inside the guest).
# A package is registered by a payload_<name> function below; xremote brings its own stage script.
set -euo pipefail
cd "$(dirname "$0")/../.."
STAGE_ROOT=${1:?usage: preinstall.sh <root-dir> <elf-dir> <package>...}
ELF_DIR=${2:?usage: preinstall.sh <root-dir> <elf-dir> <package>...}
shift 2
OPK=${OPK:-$(python3 tools/lib/opkpfad.py)}
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

payload_jarvisd() {
    cp "$ELF_DIR/jarvisd.elf" "$1/jarvisd"
    cp "$ELF_DIR/jarvisctl.elf" "$1/jarvisctl.elf"
    cp "$ELF_DIR/bridgegui.elf" "$1/bridgegui.elf"
}

payload_jarvismini() {
    cp "$ELF_DIR/jarvismini.elf" "$1/jarvismini.elf"
}

build_recipe_opk() {
    local name=$1 pkg="$WORK/$1"
    mkdir -p "$pkg/bau"
    find "pakete/$name" -maxdepth 1 -type f -exec cp {} "$pkg/" \;
    "payload_$name" "$pkg/bau"
    python3 tools/k15/mksymbol.py "pakete/$name" "$pkg/bau/symbol" > /dev/null
    (cd "$pkg" && python3 "$OPK" bauen rezept -o "$WORK/$name.opk") > "$WORK/$name.build.log" 2>&1 \
        || { cat "$WORK/$name.build.log" >&2; return 1; }
}

build_opk() {
    local name=$1
    if [ "$name" = xremote ]; then
        XR_OPK_OUT="$WORK/xremote.opk" bash tools/xremote/stage.sh "$WORK/xremote-root" > /dev/null
        return
    fi
    declare -F "payload_$name" > /dev/null || { echo "preinstall: no payload rule for package '$name'" >&2; return 1; }
    build_recipe_opk "$name"
}

rm -rf "$STAGE_ROOT"
mkdir -p "$STAGE_ROOT"
for name in "$@"; do
    build_opk "$name"
    python3 "$OPK" installieren --wurzel "$STAGE_ROOT" "$WORK/$name.opk" > "$WORK/$name.install.log" 2>&1 \
        || { cat "$WORK/$name.install.log" >&2; exit 1; }
    [ -z "${OPK_KEEP_DIR:-}" ] || cp "$WORK/$name.opk" "$OPK_KEEP_DIR/"
done
python3 -I tools/xremote/guestplan.py "$STAGE_ROOT"
rm -rf "$STAGE_ROOT/users" "$STAGE_ROOT/system/device.key" "$STAGE_ROOT/system/device.pub" "$STAGE_ROOT/system/machine-id"
echo "preinstall: $* -> $(find "$STAGE_ROOT/store" -type f | wc -l) files under $STAGE_ROOT/store"
