#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/posixsh/host/build.sh <out> [firnc] -- the shell as a host program.
set -euo pipefail
cd "$(dirname "$0")/../../.."
. tools/lib/firnenv.sh
OUT=${1:?output file}
CC=${2:-$FIRNC}
D=$(mktemp -d); trap 'rm -rf "$D"' EXIT
"$CC" --profile=kernel -c kernel/user/sh.fi -o "$D/sh.o"
as --64 -o "$D/start.o" tools/posixsh/host/start.s
entry=$(nm "$D/sh.o" | awk '$2 == "T" && $3 ~ /^_F[0-9]+\.u_start$/ { print $3 }')
ld -o "$OUT" --defsym=USER_ENTRY="$entry" "$D/start.o" "$D/sh.o"
