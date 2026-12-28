#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# usage: tools/store/publish-bundles.sh [--dry] [--force] [<app> ...]
#   One command that brings image apps (assets/apps/<app>.osp) into the signed device feed as
#   store packages. An app is packaged when the build of this checkout differs from the live
#   package (`build=` meta = sha256 of ELF + INFO + symbol, see bundlelib.sh); its version is the
#   INFO version plus the commit count (`bundle_version`), so nobody has to bump INFO by hand.
#   Without app names every app of the Store apps of tools/pkginv/plan.tsv is checked. --dry builds and
#   prints, publishes nothing. --force publishes unchanged content too.
#   A real publish needs a clean checkout: the package must be exactly what git HEAD builds.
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
DRY=0; FORCE=0; APPS=()
for a in "$@"; do
    case "$a" in
        --dry) DRY=1 ;;
        --force) FORCE=1 ;;
        -*) echo "publish-bundles: unknown option $a" >&2; exit 2 ;;
        *) APPS+=("$a") ;;
    esac
done
. "$ROOT/tools/store/bundlelib.sh"
[ ${#APPS[@]} -gt 0 ] || mapfile -t APPS < <(store_apps)

OPK=$(python3 tools/lib/opkpfad.py)
ABI=$(bash tools/store/kernel-abi.sh)
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

feed_version() { awk -F'\t' -v n="$1" '$1==n{print $2}' "$FEED_ROOT/aktuell/INDEX"; }
is_newer() { # <candidate> <live>; empty live = not in the feed yet
    [ -z "$2" ] && return 0
    [ "$1" != "$2" ] && [ "$(printf '%s\n%s\n' "$1" "$2" | sort -V | tail -1)" = "$1" ]
}

build_package() { # <app> <version> <build sha> -> $WORK/<app>-<version>.opk
    local app=$1 version=$2 build=$3 bundle=assets/apps/$1.osp prog
    prog=$(cat "$WORK/$app/prog")
    stamp_info "$ROOT/$bundle/INFO" "$2" "$WORK/$app/INFO"
    cat > "$WORK/$app/rezept" <<EOF
name=$app
version=$version
titel=$(info_value "$bundle/INFO" name)
info=$(info_value "$bundle/INFO" info)
keys=$(info_value "$bundle/INFO" keys)
handle=fenster
abi=$ABI
build=$build
datei=start $WORK/$app/bin/$prog.elf
datei=INFO $WORK/$app/INFO
datei=symbol $WORK/$app/symbol
EOF
    python3 "$OPK" bauen "$WORK/$app/rezept" -o "$WORK/$app-$version.opk" > /dev/null
}

publish_package() { # <app> <version> <opk>
    python3 "$TOOLS/store" --repo "$REPO" add "$3"
    python3 "$TOOLS/store" --repo "$REPO" verify
    bash tools/store/opk-feed-live.sh "$3" "$1 $2 as store package"
}

if [ "$DRY" = 0 ] && ! git diff --quiet HEAD; then
    echo "publish-bundles: tracked files differ from HEAD; commit first (the package must equal git HEAD)" >&2
    exit 1
fi

published=0
for app in "${APPS[@]}"; do
    bundle=assets/apps/$app.osp
    [ -f "$bundle/INFO" ] || { echo "publish-bundles: $app has no bundle $bundle" >&2; exit 1; }
    [ -n "$(info_value "$bundle/INFO" version)" ] || { echo "publish-bundles: $bundle/INFO has no version=" >&2; exit 1; }
    bundle_build "$app" "$WORK" || { echo "publish-bundles: $app build failed" >&2; exit 1; }
    build=$(bundle_content_sha "$app" "$WORK")
    version=$(bundle_version "$app")
    live=$(feed_version "$app")
    if [ "$FORCE" = 0 ] && [ "$(live_package_build "$FEED_ROOT" "$app")" = "$build" ]; then
        echo "publish-bundles: $app unchanged (feed ${live:-none}), skipped"
        continue
    fi
    if [ "$FORCE" = 0 ] && ! is_newer "$version" "$live"; then
        echo "publish-bundles: $app $version not newer than feed (${live:-none}), skipped" >&2
        continue
    fi
    build_package "$app" "$version" "$build"
    echo "publish-bundles: $app $version (feed: ${live:-none}) built"
    [ "$DRY" = 1 ] || publish_package "$app" "$version" "$WORK/$app-$version.opk"
    published=$((published + 1))
done
echo "publish-bundles: $published package(s) $([ "$DRY" = 1 ] && echo built || echo published)"
