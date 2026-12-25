#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Sourced by gates that boot the real stick: `need_stick_img <dir> [<image id>]` sets STICK_IMG,
# building it from this tree when the caller gave none. The image id `universal` selects the universal profile.
. "$(dirname "${BASH_SOURCE[0]}")/brand-env.sh"

need_stick_img() { # work directory (cleaned up by the caller), image id
    [ -n "${STICK_IMG:-}" ] && return 0
    IMAGE_ID=${2:-gate} bash tools/usbimg/build.sh "$1/stick" > "$1/stick.log" 2>&1 || { tail -20 "$1/stick.log"; echo "  FAIL  the stick does not build"; return 1; }
    STICK_IMG=$1/stick/${BRAND_FILE}-usb.img
}
