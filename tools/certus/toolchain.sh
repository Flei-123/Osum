# SPDX-License-Identifier: GPL-2.0-only
# Sourced before tools/lib/firnenv.sh by everything that compiles Certus. Needs CERTUS_REPO.
certus_use_own_pin() {
    local pin="$CERTUS_REPO/firn.toolchain" version
    [ -z "${CERTUS_FIRNC:-}${FIRN_VERSION:-}" ] && [ -f "$pin" ] || return 0
    version=$(sed -n 's/^firn \([0-9][0-9.]*\)$/\1/p' "$pin" | head -n 1)
    [ -n "$version" ] || return 0
    export FIRN_VERSION="$version"
    # A caller that already loaded the system tree's toolchain exports its compiler; it must not win.
    unset FIRNC FIRNC1
    # lib/font/fuittf.fi belongs to the system tree; the rest of an image build still compiles against it.
    export FIRN_KEEP_FONT_ALIAS=1
}
certus_use_own_pin
