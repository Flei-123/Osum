#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/certus/ensure.sh -- prints the path of the Certus ELF, building it into the cache when an input changed.
# A failed build is a failed command: callers must not ship an image without the browser by accident.
set -euo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
TREE=$(bash tools/certus/source.sh)
. "$ROOT/tools/lib/firnenv.sh"
CERTUS_FIRNC=${CERTUS_FIRNC:-"$FIRNC"}
CACHE=${CERTUS_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/osum/certus}

[ -x "$CERTUS_FIRNC" ] || { echo "certus: no compiler $CERTUS_FIRNC" >&2; exit 2; }
if [ -n "${CERTUS_TREE:-}" ]; then
    source_id=$(cd "$TREE/lib" && find -L . -type f | sort | xargs cat | sha256sum | cut -c1-40)
else
    source_id=$(basename "$TREE")
fi
inputs=$( (cat kernel/user/ulib.fi lib/icons.fi lib/utf8.fi kernel/user/uikit/uishape.fi \
    kernel/user/sysstub.s kernel/user/user.ld
    find lib/libc kernel/user/certus kernel/user/fuiapp kernel/user/uitheme -type f -not -name '*.pyc' | sort | xargs cat
    cat "$ROOT/firn.toolchain"
    sha256sum "$CERTUS_FIRNC") | sha256sum | cut -c1-16)
key="$source_id-$inputs"
elf="$CACHE/$key.elf"
if [ ! -s "$elf" ]; then
    mkdir -p "$CACHE"
    tmp=$(mktemp "$CACHE/build.XXXXXX")
    if bash kernel/user/certus/build.sh "$tmp" > "$CACHE/$key.log" 2>&1 && [ -s "$tmp" ]; then
        mv "$tmp" "$elf"
    else
        rm -f "$tmp"
        # grep finds nothing for the staging scripts' own messages; under set -e that must not hide the tail
        { grep -E '^error|undefined reference|Error' "$CACHE/$key.log" | head -10 || true; tail -5 "$CACHE/$key.log"
          echo "certus: build failed, full log in $CACHE/$key.log"; } >&2
        exit 1
    fi
fi
printf '%s\n' "$elf"
