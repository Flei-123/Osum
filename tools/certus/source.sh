#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/certus/source.sh -- prints the Certus source tree an OrientOS build compiles.
#
# The default is the commit in tools/certus/certus.revision, unpacked into the cache: the checkout in CERTUS_REPO is
# shared and may be old or half edited, so its files are never compiled directly.
# Environment: CERTUS_REPO (git repository), CERTUS_REV (other commit), CERTUS_TREE (ready directory, used as is).
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)

fail() { echo "certus source: $1" >&2; exit 2; }

if [ -n "${CERTUS_TREE:-}" ]; then
    [ -d "$CERTUS_TREE/lib/browser" ] || fail "no Certus tree in CERTUS_TREE=$CERTUS_TREE"
    printf '%s\n' "$CERTUS_TREE"
    exit 0
fi
repo=${CERTUS_REPO:-/root/certus-ui}
rev=${CERTUS_REV:-$(cat "$HERE/certus.revision")}
sha=$(git -C "$repo" rev-parse --verify --quiet "$rev^{commit}") \
    || fail "commit $rev is not in $repo (set CERTUS_REPO, or fetch it there)"
cache=${CERTUS_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/osum/certus}/src
if [ ! -d "$cache/$sha" ]; then
    mkdir -p "$cache"
    tmp=$(mktemp -d "$cache/unpack.XXXXXX")
    trap 'rm -rf "$tmp"' EXIT
    # Only revisions older than Certus' move to the pinned std carry vendor/std-win.
    std_copy=$(git -C "$repo" ls-tree --name-only "$sha" vendor/std-win)
    git -C "$repo" archive "$sha" lib tools/osum firn.toolchain $std_copy | tar -x -C "$tmp"
    # Another build may have unpacked the same commit meanwhile; both copies are identical.
    mv -T "$tmp" "$cache/$sha" 2>/dev/null || [ -d "$cache/$sha/lib" ] || fail "cannot unpack $sha into $cache"
fi
printf '%s\n' "$cache/$sha"
