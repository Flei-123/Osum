# SPDX-License-Identifier: GPL-2.0-only
# Sourced by publish-bundles.sh and check-bundles.sh: how a preinstalled app bundle is built and
# identified. Needs ROOT (repo root) and FIRNLIB exported by the caller.

PREINSTALLED_LIST=tools/store/preinstalled.txt

preinstalled_apps() {
    grep -v '^#' "$ROOT/$PREINSTALLED_LIST" | awk 'NF{print $1}'
}

info_value() { # <INFO file> <key>
    sed -n "s/^$2=//p" "$1" | head -1
}

# Release version of a package: the INFO version plus the commit count of this stand, so every
# build of changed content is strictly newer than the one before and no developer has to bump INFO.
bundle_version() { # <app>
    echo "$(info_value "$ROOT/assets/apps/$1.osp/INFO" version).$(git -C "$ROOT" rev-list --count HEAD)"
}

# INFO of a package: the bundle INFO with `version=` set to the release version. The kernel takes
# over an image bundle only when the INFO version inside the package is strictly newer than the
# image's (opkimage.fi supersede); the unchanged INFO (same version as the image) was ignored.
stamp_info() { # <INFO file> <version> <out file>
    sed "s/^version=.*/version=$2/" "$1" > "$3"
}

# Builds the program ELF and the symbol file of one bundle into <work>/<app>/ .
bundle_build() { # <app> <work>
    local app=$1 work=$2 bundle=$ROOT/assets/apps/$1.osp prog
    prog=$(grep -v '^#' "$bundle/start.txt" | awk 'NF{print $1; exit}')
    prog=${prog##*/}
    mkdir -p "$work/$app/bin"
    (cd "$ROOT" && bash tools/sync/build.sh "$work/$app/bin" 0 "$prog") > "$work/$app/build.txt" 2>&1 \
        || { tail -10 "$work/$app/build.txt" >&2; return 1; }
    python3 "$ROOT/tools/k15/mksymbol.py" "$bundle" "$work/$app/symbol"
    echo "$prog" > "$work/$app/prog"
}

# The identity of what a package ships: the three files that end up in it. Stamped into the signed
# package meta as `build=` and recomputed by check-bundles.sh, so "store == main" is checkable.
# The INFO enters stamped with a fixed version: the identity must not change with every commit.
bundle_content_sha() { # <app> <work>
    local app=$1 work=$2
    stamp_info "$ROOT/assets/apps/$app.osp/INFO" 0 "$work/$app/INFO.identity"
    cat "$work/$app/bin/$(cat "$work/$app/prog").elf" "$work/$app/INFO.identity" "$work/$app/symbol" \
        | sha256sum | awk '{print $1}'
}

# The `build=` of the package the live INDEX offers for <app>; empty when none.
live_package_build() { # <feed root> <app>
    local file
    file=$(awk -F'\t' -v n="$2" '$1==n{print $5}' "$1/aktuell/INDEX")
    [ -n "$file" ] || return 0
    python3 "$ROOT/tools/store/pkgmeta.py" "$1/aktuell/$file" build
}
