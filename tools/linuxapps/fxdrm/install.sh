#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/linuxapps/fxdrm/install.sh <root> -- make Google's (glibc) Widevine module usable in a musl Firefox root that has gcompat.
# Called by prep-firefox.sh before mkroot. See README.md.
set -euo pipefail
ROOT=${1:?root dir}
[ -f "$ROOT/lib/libgcompat.so.0" ] || { echo "fxdrm: gcompat is not installed in $ROOT"; exit 1; }
# musl answers libc.so.6 and friends itself and loads only the loader name from disk: that name must be the shim
# itself (not gcompat's loader program), so the module gets the glibc symbols without LD_PRELOAD (which hangs Firefox).
ln -sfn libgcompat.so.0 "$ROOT/lib/ld-linux-x86-64.so.2"
# Alpine hides Widevine because gcompat is normally missing there; with the shim in the pack the reason is gone.
# The user still has to allow DRM in Firefox before anything is downloaded.
VENDOR=$ROOT/usr/lib/firefox/browser/defaults/preferences/vendor.js
grep -q 'gmp-widevinecdm' "$VENDOR" || { echo "fxdrm: $VENDOR no longer mentions Widevine, check this step"; exit 1; }
sed -i '/Disable Widevine CDM support/d; /media\.gmp-widevinecdm\./d' "$VENDOR"
