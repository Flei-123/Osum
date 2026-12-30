#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Terminal key gate: a held key must repeat (letter and arrow), see keys.py for the checks.
set -uo pipefail
cd "$(dirname "$0")/../.."
TMPD=$(mktemp -d)
trap 'rm -rf "$TMPD"' EXIT
export DESIGNBUILD="$TMPD/build"
: > "$TMPD/flag"
bash tools/design/eh6.sh "$TMPD/run" accel=kvm tafel=nein extra=keylog moreprogs=term "xfile=/etc/termdump=$TMPD/flag" drehbuch=tools/termr3/keys.txt > "$TMPD/run.log" 2>&1
S="$TMPD/run/serial.txt"
[ -n "${KEYS_KEEP:-}" ] && { mkdir -p "$KEYS_KEEP"; cp "$S" "$TMPD/run.log" "$KEYS_KEEP/"; }
python3 tools/termr3/keys.py "$S"
