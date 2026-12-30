#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/statussym/run.sh -- network, Bluetooth, sound and battery state is drawn by fUi's ds_symbol through
# kernel/user/netsym/statussym.fi only. Red when a program picks an old Fluent status glyph or calls
# ds_symbol.draw itself.   bash tools/statussym/run.sh
set -uo pipefail
cd "$(dirname "$0")/../.."

GLYPH='ds_icons_names\.(WIFI[A-Z0-9_]*|BLUETOOTH[A-Z0-9_]*|BATTERY[A-Z0-9_]*|VOLUME[A-Z0-9_]*|MIC[A-Z0-9_]*|LAN)\b'
DIRECT='ds_symbol\.draw\('
ADAPTER=netsym/statussym.fi
# Category and control icons (device classes, player buttons, mode tiles, page heads, settings row signs), not live state.
ALLOWED='^(devmgr/dmicon|tmpages|welcome_pages|vplay/vpbar|qsmodes|scenedemo|launcher/pvcmd)\.fi$|^(setbt|setmixer|settings/(sethome|setpages|setsign|setwallpaper))\.fi$'
# Still on glyphs although they show a live value: the settings page rows only take a glyph word, not a drawn
# symbol. Remove both entries once fuiscene.page offers a drawn sign.
PENDING='^settings/(setwifilist|setbtlist)\.fi$'

scan() {
    local root=$1
    (cd "$root" && grep -rlaE "$GLYPH" --include='*.fi' . | sed 's|^\./||' | grep -vE "$ALLOWED" | grep -vE "$PENDING")
    (cd "$root" && grep -rlaE "$DIRECT" --include='*.fi' . | sed 's|^\./||' | grep -vx "$ADAPTER")
}

fail=0
found=$(scan kernel/user)
if [ -n "$found" ]; then
    printf 'FAIL old status symbol path in:\n%s\n' "$found"
    fail=1
else
    echo "OK   status symbols come from the shared set"
fi

D=$(mktemp -d)
trap 'rm -rf "$D"' EXIT
echo 'let id: i64 = ds_icons_names.WIFI_1' > "$D/glyph.fi"
echo 'ds_symbol.draw(z, 0, 0, 0 as u32, 0.0, 0.0, 8.0, 0)' > "$D/direct.fi"
if [ "$(scan "$D" | sort | tr '\n' ' ')" = "direct.fi glyph.fi " ]; then
    echo "OK   counter-probe: both planted old paths are found"
else
    echo "FAIL counter-probe: the scan misses a planted old path"
    fail=1
fi
exit $fail
