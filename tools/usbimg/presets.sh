#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Preinstalled store packages per image profile (sourced by build.sh).
# The base image carries no package; test = base + PRESET_PACKAGES.

preset_default() {
    case "$1" in
        test) echo "jarvisd xremote" ;;
        universal) echo "jarvisd" ;;
    esac
    return 0
}

preset_has() {
    case " $PRESET_PACKAGES " in *" $1 "*) return 0 ;; esac
    return 1
}

# programs build.sh compiles only for the package: they live in /apps/<package>.osp/bin, never in /bin
preset_payload_progs() {
    case "$1" in
        jarvisd) echo "jarvisctl bridgegui" ;;
        jarvismini) echo "jarvismini" ;;
    esac
}

preset_payload_apps() {
    case "$1" in
        jarvisd) echo "jarvisd" ;;
    esac
}

# helpers in /bin that only make sense next to the package
preset_helper_progs() {
    case "$1" in
        jarvismini) echo "snip snipt" ;;
    esac
}

preset_helper_apps() {
    case "$1" in
        jarvismini) echo "jmlink" ;;
    esac
}

preset_appreg_ids() {
    case "$1" in
        jarvismini) echo "jarvismini snip snipt" ;;
        xremote) echo "xremote freeviewer-host" ;;
    esac
}

preset_known() {
    echo "jarvisd jarvismini xremote"
}
