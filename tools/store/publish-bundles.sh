#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# usage: tools/store/publish-bundles.sh [--dry] [--force] [<app> ...]
#   One command that brings image apps (assets/apps/<app>.osp) into the signed device feed as
#   store packages. The bundle INFO `version=` is the single version source: an app is packaged
#   only when it is NEWER than what the live INDEX offers, so a code change that bumps INFO
#   version is all a developer does. Without app names every app of tools/store/preinstalled.txt
#   is checked. --dry builds and prints, publishes nothing. --force publishes equal versions too.
#   Every package is stamped `abi=<kernel app ABI of this stand>` (tools/store/kernel-abi.sh); a device
#   with an older kernel ABI refuses it and keeps the installed version.
#   Env: FEED_ROOT (default /srv/store/osum)  STORE_REPO / STORE_TOOLS as in certus-opk-live.sh
set -euo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
export FIRNLIB="$ROOT/lib"
FEED_ROOT=${FEED_ROOT:-/srv/store/osum}
REPO=${STORE_REPO:-/srv/store}
TOOLS=${STORE_TOOLS:-/root/orientstore/werkzeug}
LIST=tools/store/preinstalled.txt
DRY=0; FORCE=0; APPS=()
for a in "$@"; do
    case "$a" in
        --dry) DRY=1 ;;
        --force) FORCE=1 ;;
        -*) echo "publish-bundles: unknown option $a" >&2; exit 2 ;;
        *) APPS+=("$a") ;;
    esac
done
[ ${#APPS[@]} -gt 0 ] || mapfile -t APPS < <(grep -v '^#' "$LIST" | awk 'NF{print $1}')

OPK=$(python3 tools/lib/opkpfad.py)
ABI=$(bash tools/store/kernel-abi.sh)
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

info_value() { sed -n "s/^$2=//p" "$1" | head -1; }
feed_version() { awk -F'\t' -v n="$1" '$1==n{print $2}' "$FEED_ROOT/aktuell/INDEX"; }
is_newer() { # <candidate> <live>; empty live = not in the feed yet
    [ -z "$2" ] && return 0
    [ "$1" != "$2" ] && [ "$(printf '%s\n%s\n' "$1" "$2" | sort -V | tail -1)" = "$1" ]
}

build_package() { # <app> <version> -> $WORK/<app>-<version>.opk
    local app=$1 version=$2 bundle=assets/apps/$1.osp prog
    prog=$(grep -v '^#' "$bundle/start.txt" | awk 'NF{print $1; exit}')
    prog=${prog##*/}
    mkdir -p "$WORK/$app/bin"
    bash tools/sync/build.sh "$WORK/$app/bin" 0 "$prog" > "$WORK/$app/build.txt" 2>&1 \
        || { tail -10 "$WORK/$app/build.txt" >&2; return 1; }
    python3 tools/k15/mksymbol.py "$bundle" "$WORK/$app/symbol"
    cat > "$WORK/$app/rezept" <<EOF
name=$app
version=$version
titel=$(info_value "$bundle/INFO" name)
info=$(info_value "$bundle/INFO" info)
keys=$(info_value "$bundle/INFO" keys)
handle=fenster
abi=$ABI
datei=start $WORK/$app/bin/$prog.elf
datei=INFO $ROOT/$bundle/INFO
datei=symbol $WORK/$app/symbol
EOF
    python3 "$OPK" bauen "$WORK/$app/rezept" -o "$WORK/$app-$version.opk" > /dev/null
}

publish_package() { # <app> <version> <opk>
    python3 "$TOOLS/store" --repo "$REPO" add "$3"
    python3 "$TOOLS/store" --repo "$REPO" verify
    bash tools/store/opk-feed-live.sh "$3" "$1 $2 as store package"
}

published=0
for app in "${APPS[@]}"; do
    bundle=assets/apps/$app.osp
    [ -f "$bundle/INFO" ] || { echo "publish-bundles: $app has no bundle $bundle" >&2; exit 1; }
    version=$(info_value "$bundle/INFO" version)
    [ -n "$version" ] || { echo "publish-bundles: $bundle/INFO has no version=" >&2; exit 1; }
    live=$(feed_version "$app")
    if [ "$FORCE" = 0 ] && ! is_newer "$version" "$live"; then
        echo "publish-bundles: $app $version not newer than feed (${live:-none}), skipped"
        continue
    fi
    build_package "$app" "$version" || { echo "publish-bundles: $app build failed" >&2; exit 1; }
    echo "publish-bundles: $app $version (feed: ${live:-none}) built"
    [ "$DRY" = 1 ] || publish_package "$app" "$version" "$WORK/$app-$version.opk"
    published=$((published + 1))
done
echo "publish-bundles: $published package(s) $([ "$DRY" = 1 ] && echo built || echo published)"
