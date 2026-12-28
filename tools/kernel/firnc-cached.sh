#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/kernel/firnc-cached.sh -- the "$FIRNC" of tools/lib/firnenv.sh: firnc with the program object cache in front.
#
# A `-c` step of a kernel/ source of the tree in the current directory comes from tools/kernel/buildcache.sh (bc_cc).
# Everything else (links, other --emit forms, host tools, copies with a foreign FIRNLIB, flags unknown here) goes straight to
# the compiler named by FIRNC_REAL, so a script never has to know which of the two it calls.
set -uo pipefail
REAL=${FIRNC_REAL:?firnc-cached.sh: source tools/lib/firnenv.sh first}

SOURCE="" OBJECT="" OBJECT_ONLY=no
FLAGS=()
is_plain_program_compile() {
    while [ $# -gt 0 ]; do
        case $1 in
            -c|--object) OBJECT_ONLY=yes ;;
            -o) [ $# -ge 2 ] || return 1; OBJECT=$2; shift ;;
            --profile=*|--opt-level=*|--no-opt|--no-pass=*|--unsafe=*|--ownership=*|--borrow=*|--moves=*|--race=*|--no-gc|--cpu=*) FLAGS+=("$1") ;;
            kernel/*.fi) [ -z "$SOURCE" ] || return 1; SOURCE=$1 ;;
            *) return 1 ;;
        esac
        shift
    done
    [ "$OBJECT_ONLY" = yes ] && [ -n "$OBJECT" ] && [ -f "$SOURCE" ] && [ "${FIRNLIB:-}" = "$PWD/lib" ]
}

is_plain_program_compile "$@" || exec "$REAL" "$@"

ROOT=$PWD
. "$(dirname "${BASH_SOURCE[0]}")/buildcache.sh"
BC_QUIET=${BC_QUIET-1}
bc_cc "$OBJECT" "$SOURCE" "$REAL" "${FLAGS[@]}"
