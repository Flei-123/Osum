#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# usage: tools/lib/extprog.sh <name>
#   Builds (or reuses from the cache) a program that needs its own recipe, kernel/user/<name>/build.sh,
#   because it links runtime code of the Certus tree. Those recipes are the registry: a program in PROGS
#   with such a file is built here (today: certus, wasmhost). Prints the ELF path; exit 1 and no output
#   when it cannot be built (the caller decides whether a placeholder exists).
#   Env: CERTUS_REPO (default /root/certus-ui), CERTUS_FIRNC
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
name=${1:?usage: extprog.sh <name>}
recipe=kernel/user/$name/build.sh
CERTUS_REPO=${CERTUS_REPO:-/root/certus-ui}
. "$ROOT/tools/lib/firnenv.sh"
CERTUS_FIRNC=${CERTUS_FIRNC:-"$FIRNC"}
CACHE=${XDG_CACHE_HOME:-$HOME/.cache}/osum/$name

[ -f "$recipe" ] || { echo "extprog: no recipe $recipe" >&2; exit 1; }
[ -d "$CERTUS_REPO/lib/browser" ] && [ -x "$CERTUS_FIRNC" ] || { echo "extprog: no Certus tree ($CERTUS_REPO) or compiler" >&2; exit 1; }
head=$(git -C "$CERTUS_REPO" rev-parse HEAD 2>/dev/null || echo nogit)
dirty=$(git -C "$CERTUS_REPO" status --porcelain --untracked-files=no 2>/dev/null | sha256sum | cut -c1-16)
# Everything a recipe stages from this checkout: a missing input here would serve a stale ELF.
inputs=$( (cat kernel/user/ulib.fi lib/icons.fi lib/utf8.fi kernel/user/sysstub.s kernel/user/user.ld
    find lib/libc kernel/user/uikit kernel/user/fuiapp kernel/user/uitheme kernel/user/certus "kernel/user/$name" \
        -type f ! -name '*.md' | sort -u | xargs cat
    sha256sum "$CERTUS_FIRNC") | sha256sum | cut -c1-16)
key="$head-$dirty-$inputs"
elf="$CACHE/$key.elf"
if [ ! -s "$elf" ]; then
    mkdir -p "$CACHE"
    tmp=$(mktemp "$CACHE/build.XXXXXX")
    if bash "$recipe" "$tmp" > "$CACHE/$key.log" 2>&1 && [ -s "$tmp" ]; then
        mv "$tmp" "$elf"
    else
        rm -f "$tmp"
        tail -5 "$CACHE/$key.log" >&2
        exit 1
    fi
fi
printf '%s\n' "$elf"
