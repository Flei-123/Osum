# SPDX-License-Identifier: GPL-2.0-only
# Sourced by prep scripts that need an Electron test app: the Electron runtime of the pinned VSCodium .deb with a test
# application of ours in resources/app. Needs REPO set to the repository root. CODIUM_DEB=<file> skips the download.
CODIUM_VERSION=1.143.17232
CODIUM_SHA256=$(cut -d' ' -f1 "$REPO/tools/vscodium/codium.sha256")

fetch_codium() { # <workdir>
    CODIUM_DEB=${CODIUM_DEB:-$1/dl/codium_${CODIUM_VERSION}_amd64.deb}
    if [ ! -r "$CODIUM_DEB" ]; then
        mkdir -p "$(dirname "$CODIUM_DEB")"
        curl -fsSL -o "$CODIUM_DEB" \
            "https://github.com/VSCodium/vscodium/releases/download/$CODIUM_VERSION/codium_${CODIUM_VERSION}_amd64.deb"
    fi
    echo "$CODIUM_SHA256  $CODIUM_DEB" | sha256sum -c --quiet
}

# Only the Electron runtime of VSCodium: its own application (resources/app) is replaced by ours.
install_electron() { # <workdir> <target directory> <our application directory>
    local tree="$1/deb"
    rm -rf "$tree"
    dpkg-deb -x "$CODIUM_DEB" "$tree"
    rm -rf "$tree/usr/share/codium/resources/app" "$tree/usr/share/codium/bin"
    mkdir -p "$2"
    cp -a "$tree/usr/share/codium/." "$2/"
    mkdir -p "$2/resources/app"
    cp "$3/package.json" "$3/main.js" "$2/resources/app/"
    rm -rf "$tree"
}

# What `lxapp <name> start` reads: the package's lx.app and the two installed marks.
install_launch_config() { # <root> <name> <process> <command line>
    mkdir -p "$1/apps/$2.osp" "$1/usr/share/lx"
    printf 'exec=%s\ncheck=%s\nproc=%s\n' "$4" "${4%% *}" "$3" > "$1/apps/$2.osp/lx.app"
    echo installed > "$1/usr/share/lx/$2.installed"
    echo installed > "$1/usr/share/lx/linuxrt.installed"
}
