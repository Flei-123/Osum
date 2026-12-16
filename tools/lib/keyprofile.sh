# SPDX-License-Identifier: GPL-2.0-only
# Module key policy for a build (r1423). The checked-in lib/modpolicy/policydata.fi is the TEST
# policy, so gates and their build caches use the plain tree; release and transition builds get a
# lib/ copy with a generated policy. Sourced by tools/build-kernel.sh and tools/usbimg/build.sh.

# keyprofile_lib <profile> <src lib> <dest dir> [mkpolicy args...]: copies <src lib> to <dest dir>/lib,
# writes the profile's policy into it and exports FIRNLIB=<dest dir>/lib.
keyprofile_lib() {
    local profile=$1 src=$2 dest=$3
    shift 3
    cp -a "$src" "$dest/lib" || return 1
    python3 tools/module/mkpolicy.py "$dest/lib/modpolicy/policydata.fi" --profile "$profile" "$@" >/dev/null \
        || { echo "mkpolicy failed for profile $profile" >&2; return 1; }
    export FIRNLIB="$dest/lib"
}
