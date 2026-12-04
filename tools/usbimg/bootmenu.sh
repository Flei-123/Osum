#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Writes the boot menu of the stick in osboot.cfg grammar from menu.template.cfg.
# The reasons for every entry are in docs/STICK-MENUE.md; the file carries no comments.
#   IMAGE_PROFILE=personal|public BRAND_PRODUCT=<name> [LIVE_ROOT=1] [ROOT_FROM_PART=0|1] bash bootmenu.sh <out.cfg>
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
CFG=${1:?output path}
PROFILE=${IMAGE_PROFILE:?IMAGE_PROFILE}
PRODUCT=${BRAND_PRODUCT:?BRAND_PRODUCT}
MAX_TITLE=60
MAX_ENTRIES=16

fail() { printf '== %s\n' "$*" >&2; exit 1; }

cp "$HERE/menu.template.cfg" "$CFG"
sed -i "s|@BRAND_PRODUCT@|$PRODUCT|g" "$CFG"
! grep -q '@BRAND_PRODUCT@' "$CFG" || fail "a placeholder is left in the boot menu"

LIVE_ARGS=()
[ "${LIVE_ROOT:-0}" = 1 ] && LIVE_ARGS=(--live-root)
python3 -I "$HERE/profilemenu.py" "$CFG" "$PRODUCT" "$PROFILE" "${LIVE_ARGS[@]}" || fail "the profile boot menu could not be written"
[ "$PROFILE" = public ] && { grep -qx "entry Install $PRODUCT" "$CFG" || fail "the entry 'Install $PRODUCT' is missing"; }
[ "$PROFILE" = public ] && { python3 -I "$HERE/release_filter.py" "$CFG" || fail "the release boot menu could not be filtered"; }
[ "$PROFILE" = personal ] && { python3 -I "$HERE/diagentries.py" "$CFG" "$PRODUCT" || fail "the diagnose boot entries could not be written"; }
if [ "${ROOT_FROM_PART:-1}" = 1 ]; then
    python3 -I "$HERE/../bootloader/menucfg.py" "$CFG" $((MAX_ENTRIES - 2))
    python3 -I "$HERE/rootmode.py" "$CFG" || fail "rootmode.py failed"
fi
[ "$PROFILE" = personal ] && { python3 -I "$HERE/slowstick.py" "$CFG" "$PRODUCT" || fail "the slow stick entry could not be written"; }
python3 -I "$HERE/../bootloader/menucfg.py" "$CFG" "$MAX_ENTRIES"

! grep -qE '^[[:space:]]*#' "$CFG" || fail "the boot menu carries comment lines"
TOO_LONG=$(sed -n 's/^entry //p' "$CFG" | awk -v max="$MAX_TITLE" 'length($0) > max')
[ -z "$TOO_LONG" ] || fail "boot menu entry longer than $MAX_TITLE characters: $TOO_LONG"
