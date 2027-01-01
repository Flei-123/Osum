#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# usage: tools/xremote/build-ui.sh <out.elf> -- the window of the X-Remote package (the bundle's `start`).
set -euo pipefail
cd "$(dirname "$0")/../.."
OUT=${1:?usage: build-ui.sh <out.elf>}
export FIRNLIB="$PWD/lib"
. tools/lib/firnenv.sh
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
"$FIRNC" --profile=app -c kernel/user/fvviewer.fi -o "$T/ui.o"
ld -T kernel/user/user.ld -o "$OUT" "$T/ui.o"
strip --strip-all "$OUT"
