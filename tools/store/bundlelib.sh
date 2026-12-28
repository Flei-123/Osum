# SPDX-License-Identifier: GPL-2.0-only
# Sourced by publish-bundles.sh, check-bundles.sh and tools/storeapps/run.sh: how a preinstalled app bundle is built and
# identified. Needs ROOT (repo root) and FIRNLIB exported by the caller.

store_apps() {
    python3 "$ROOT/tools/pkginv/plan.py" store-apps | awk '{print $1}'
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

# An app with its own recipe (tools/store/builders/<app>.sh <out.elf>) is not a plain Osum program.
build_program() { # <app> <program> <bin dir>
    if [ -f "$ROOT/tools/store/builders/$1.sh" ]; then
        (cd "$ROOT" && bash "tools/store/builders/$1.sh" "$3/$2.elf")
    else
        (cd "$ROOT" && bash tools/sync/build.sh "$3" 0 "$2")
    fi
}

# Builds the program ELF and the symbol file of one bundle into <work>/<app>/ .
bundle_build() { # <app> <work>
    local app=$1 work=$2 bundle=$ROOT/assets/apps/$1.osp prog
    prog=$(grep -v '^#' "$bundle/start.txt" | awk 'NF{print $1; exit}')
    prog=${prog##*/}
    mkdir -p "$work/$app/bin"
    build_program "$app" "$prog" "$work/$app/bin" > "$work/$app/build.txt" 2>&1 \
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

# Builds the signed-package input of one bundle; needs WORK, OPK (the opk tool) and ABI.
build_package() { # <app> <version> <build sha> -> $WORK/<app>-<version>.opk
    local app=$1 version=$2 build=$3 bundle=$ROOT/assets/apps/$1.osp prog
    prog=$(cat "$WORK/$app/prog")
    stamp_info "$bundle/INFO" "$2" "$WORK/$app/INFO"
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

# The `build=` of the package the live INDEX offers for <app>; empty when none.
live_package_build() { # <feed root> <app>
    local file
    file=$(awk -F'\t' -v n="$2" '$1==n{print $5}' "$1/aktuell/INDEX")
    [ -n "$file" ] || return 0
    python3 "$ROOT/tools/store/pkgmeta.py" "$1/aktuell/$file" build
}
