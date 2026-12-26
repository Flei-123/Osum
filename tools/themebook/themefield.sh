#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# theme_field <file.theme> <key>: one setting of a theme file, read by the system's own reader, so that a build
# script never parses theme files itself. Source after tools/lib/firnenv.sh.

THEMETOOL_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)

theme_tool() {
    local source="$THEMETOOL_ROOT/tools/themebook/themetool.fi"
    local bin
    bin="$FIRN_CACHE/themetool-$(md5sum < "$source" | cut -c1-12)"
    if [ ! -x "$bin" ]; then
        mkdir -p "$FIRN_CACHE"
        if ! FIRNLIB="$THEMETOOL_ROOT/lib" "$FIRNC" --profile=app "$source" -o "$bin.$$" > "$bin.log" 2>&1; then
            grep -a '^error' "$bin.log" >&2
            return 1
        fi
        mv -f "$bin.$$" "$bin"
    fi
    printf '%s\n' "$bin"
}

theme_field() {
    local tool
    tool=$(theme_tool) || return 1
    "$tool" field "$1" "$2"
}
