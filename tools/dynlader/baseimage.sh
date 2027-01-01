# SPDX-License-Identifier: GPL-2.0-only
# Sourced by run.sh and herkunft.sh.

BUILD_SCRIPT=${BUILD_SCRIPT:-tools/usbimg/build.sh}

# True when the image build puts a musl loader on the image itself (it comes with Store packages only).
base_image_has_musl() {
    grep -v '^[[:space:]]*#' "$BUILD_SCRIPT" | grep 'ld-musl' > /dev/null
}
