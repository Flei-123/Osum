#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# usage: FIRN_REPO=$(bash tools/lib/firnweb.sh)
#   Prints a Firn tree for WASM apps that matches firn.toolchain: compiler and lib of the installed toolchain,
#   web loader, demos and Node host from the very commit that toolchain was built from. A hand-kept checkout
#   drifts from the pin, so the gates must not build against one. An already set FIRN_REPO wins.
#   Env: FIRN_GIT (Firn clone that holds the pinned commit)
set -uo pipefail
[ -z "${FIRN_REPO:-}" ] || { printf '%s\n' "$FIRN_REPO"; exit 0; }
. "$(dirname "${BASH_SOURCE[0]}")/firnenv.sh"
FIRN_GIT=${FIRN_GIT:-/root/jarvis/projects/u_DiS4in7esMF1/firn}
read -r commit _ < "$FIRN_TOOLCHAIN/COMMIT" || firnenv_fail "no COMMIT in $FIRN_TOOLCHAIN"
tree="$FIRN_CACHE/web-$commit"
if [ ! -d "$tree" ]; then
    git -C "$FIRN_GIT" cat-file -e "$commit^{commit}" 2>/dev/null \
        || firnenv_fail "$FIRN_GIT does not hold the pinned commit $commit (git fetch there, or set FIRN_GIT)"
    mkdir -p "$FIRN_CACHE"
    tmp=$(mktemp -d "$FIRN_CACHE/web.XXXXXX") || firnenv_fail "cannot create a directory in $FIRN_CACHE"
    trap 'rm -rf "$tmp"' EXIT
    git -C "$FIRN_GIT" archive "$commit" demos tools/wasm | tar -x -C "$tmp" \
        || firnenv_fail "cannot export the web files of $commit"
    mkdir -p "$tmp/compiler/target/release"
    ln -s "$FIRN_TOOLCHAIN/bin/firnc" "$tmp/compiler/target/release/firnc"
    ln -s "$FIRN_TOOLCHAIN/lib" "$tmp/lib"
    # Parallel runs race for the same name; the loser keeps the winner's identical tree.
    mv -T "$tmp" "$tree" 2>/dev/null || [ -d "$tree" ] || firnenv_fail "cannot create $tree"
fi
printf '%s\n' "$tree"
