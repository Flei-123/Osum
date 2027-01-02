#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
FIRN_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
FIRN_HOME=${FIRN_HOME:-$HOME/.firn}

firnenv_fail() {
    printf 'firnenv: %s\n' "$1" >&2
    exit 1
}

firnenv_version() {
    if [ -n "${FIRN_VERSION:-}" ]; then
        printf '%s\n' "$FIRN_VERSION"
        return 0
    fi
    local pin="$FIRN_ROOT/firn.toolchain" word version
    [ -f "$pin" ] || firnenv_fail "firn.toolchain is missing in $FIRN_ROOT"
    read -r word version < "$pin"
    [ "$word" = firn ] && [[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] \
        || firnenv_fail "firn.toolchain must contain 'firn X.Y.Z'"
    printf '%s\n' "$version"
}

firnenv_link_font_alias() {
    local target="$FIRN_TOOLCHAIN/lib/font/ttf.fi" link="$FIRN_ROOT/lib/font/fuittf.fi"
    [ -f "$target" ] || return 0
    [ "$(readlink "$link" 2>/dev/null)" = "$target" ] && return 0
    mkdir -p "$FIRN_ROOT/lib/font"
    ln -sfn "$target" "$link"
}

# Since Firn 0.1.6158 raw pointers outside `unsafe` are errors by default and kernel/ is not marked yet, so both
# compilers of this tree are scripts that switch the check off. The toolchain commit is part of the script: the object
# caches that hash it see a new compiler.
FIRN_UNMARKED_FLAG=--unsafe=off
firnenv_unmarked() { # <script> <compiler>
    local script=$1 body tmp
    body=$(printf '#!/bin/sh\n# firnc %s\nexec "%s" %s "$@"' "$(cat "$FIRN_TOOLCHAIN/COMMIT")" "$2" "$FIRN_UNMARKED_FLAG")
    printf '%s\n' "$body" | cmp -s - "$script" && return 0
    mkdir -p "$(dirname "$script")" || firnenv_fail "cannot create $(dirname "$script")"
    tmp=$(mktemp "$script.XXXXXX") || firnenv_fail "cannot create a temporary file for $script"
    printf '%s\n' "$body" > "$tmp" && chmod +x "$tmp" && mv -f "$tmp" "$script" || firnenv_fail "cannot write $script"
}

firnenv_need_firnc1() {
    local bin="$FIRN_CACHE/bin/firnc1-bin" tmp
    [ "$FIRNC1" = "$FIRN_CACHE/bin/firnc1" ] || { [ -x "$FIRNC1" ] && return 0; firnenv_fail "no compiler at $FIRNC1"; }
    if [ ! -x "$bin" ]; then
        ln -sfn "$FIRN_TOOLCHAIN/lib" "$FIRN_CACHE/lib"
        tmp=$(mktemp "$bin.XXXXXX") || firnenv_fail "cannot create a temporary file for firnc1"
        if ! "$FIRNC" "$FIRN_TOOLCHAIN/src/firnc1.fi" -o "$tmp" > "$tmp.log" 2>&1; then
            tail -5 "$tmp.log" >&2
            rm -f "$tmp" "$tmp.log"
            firnenv_fail "building firnc1 failed"
        fi
        chmod +x "$tmp"
        rm -f "$tmp.log"
        mv -f "$tmp" "$bin"
    fi
    firnenv_unmarked "$FIRNC1" "$bin"
}

FIRN_VERSION_USED=$(firnenv_version)
FIRN_TOOLCHAIN="$FIRN_HOME/versions/$FIRN_VERSION_USED"
[ -x "$FIRN_TOOLCHAIN/bin/firnc" ] && [ -d "$FIRN_TOOLCHAIN/lib" ] \
    || firnenv_fail "Firn $FIRN_VERSION_USED is not installed (run: firn install $FIRN_VERSION_USED)"

FIRNC="$FIRN_ROOT/tools/kernel/firnc-cached.sh"
FIRN_STD="$FIRN_TOOLCHAIN/lib/std"
FIRN_CACHE="${XDG_CACHE_HOME:-$HOME/.cache}/osum-firn/$FIRN_VERSION_USED"
FIRNC0="$FIRN_CACHE/bin/firnc0"
firnenv_unmarked "$FIRNC0" "$FIRN_TOOLCHAIN/bin/firnc"
# $FIRNC is the compiler behind the shared program cache, FIRNC_REAL the compiler itself (yours, if you set FIRNC).
case ${FIRNC:-} in
    */firnc-cached.sh) FIRNC_REAL=${FIRNC_REAL:-$FIRNC0} ;;
    *) FIRNC_REAL=${FIRNC:-$FIRNC0} ;;
esac
FIRNC1=${FIRNC1:-$FIRN_CACHE/bin/firnc1}
# jarvisd holds the video encoder, which is three times slower at the default level; run-time checks stay in.
# Up to Firn 0.1.6070 the loop vectorizer uses SSE4.1 (pextrq), a baseline CPU then stops with an invalid opcode.
JARVISD_OPT=(--opt-level=release-safe --no-pass=vectorize)

# Extra compiler flags of one program, for every build that produces it. The viewer decodes video on the CPU:
# the default level (dev-fast) costs it about a fifth of the decode time per frame.
prog_opt() {
    case $1 in
        viewer) echo "--opt-level=release-safe --no-pass=vectorize" ;;
    esac
}
export FIRN_USE_AS="${FIRN_USE_AS-1}"
export FIRNLIB="$FIRN_ROOT/lib"
export FIRNC FIRNC_REAL FIRNC0 FIRNC1 FIRN_STD FIRN_TOOLCHAIN
firnenv_link_font_alias

# The compiler's own sources in the layout its imports expect: <dir>/bin/firnc1.fi beside <dir>/lib.
firnenv_compiler_source() { # <dir>
    mkdir -p "$1"
    ln -sfn "$FIRN_TOOLCHAIN/src" "$1/bin"
    ln -sfn "$FIRN_TOOLCHAIN/lib" "$1/lib"
}

firnenv_prepare_old_tree() {
    local tree=$1 legacy
    [ -f "$tree/tools/lib/firnenv.sh" ] && return 0
    legacy="$tree/vendor/firn"
    [ -x "$legacy/bin/firnc" ] && return 0
    firnenv_need_firnc1
    mkdir -p "$legacy/bin"
    printf '#!/bin/sh\nexport FIRN_USE_AS="${FIRN_USE_AS-1}" FIRNC_REAL="%s"\nexec "%s" "$@"\n' "$FIRNC_REAL" "$FIRNC" > "$legacy/bin/firnc"
    chmod +x "$legacy/bin/firnc"
    ln -sfn "$FIRNC1" "$legacy/bin/firnc1"
    ln -sfn "$FIRN_TOOLCHAIN/lib" "$legacy/lib"
}
