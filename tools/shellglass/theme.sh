#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/shellglass/theme.sh -- gate "the stylesheet travels with its theme": in a guest, `theme import` takes the `.fss`
# beside the file, apply installs it, a theme without one empties it, revert brings it back; "save as" and export
# copy it along, remove deletes it.
set -uo pipefail
cd "$(dirname "$0")/../.."
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
sed 's/^name *=.*/name = Crimson/' assets/themes/mitternacht.theme > "$T/crimson.theme"
bash tools/themestore/build.sh "$T/g" xfile="/crimson.theme=$T/crimson.theme" xfile="/crimson.fss=$PWD/tools/shellglass/foreign.fss" \
    script='theme import /crimson.theme crimson;theme apply crimson;echo MARK1;cat /etc/style.fss;theme apply tafel;echo MARK2;cat /etc/style.fss;echo MARK3;theme revert;cat /etc/style.fss;echo MARK4;theme save crimson Copycat;theme apply tafel;theme apply copycat;cat /etc/style.fss;echo MARK5;theme export copycat /out.theme;cat /out.fss;echo MARK6;theme apply tafel;cat /users/root/.config/fui/themes/copycat.fss;cat /users/root/config/themes/copycat.fss;echo MARK7;theme remove copycat;cat /users/root/.config/fui/themes/copycat.fss;cat /users/root/config/themes/copycat.fss;echo MARK8;exit' > "$T/boot.log" 2>&1
between() { sed -n "/^$1/,/^$2/p" "$T/g/serial.txt" | grep -ac 'rgba(110, 10, 30'; }
fail=0
check() { # <description> <got> <want: some|none>
    local ok=0
    { [ "$3" = some ] && [ "$2" -gt 0 ]; } && ok=1
    { [ "$3" = none ] && [ "$2" = 0 ]; } && ok=1
    if [ $ok = 1 ]; then printf '  OK    %s\n' "$1"; else printf '  FAIL  %s\n' "$1"; fail=1; fi
}
grep -aq '^MARK8' "$T/g/serial.txt" || { echo "  FAIL  the guest script did not finish"; tail -5 "$T/boot.log"; exit 1; }
check "apply installs the stylesheet of an imported theme" "$(between MARK1 MARK2)" some
check "a theme without one leaves none" "$(between MARK2 MARK3)" none
check "revert brings it back" "$(between MARK3 MARK4)" some
check "save as copies the stylesheet" "$(between MARK4 MARK5)" some
check "export copies the stylesheet" "$(between MARK5 MARK6)" some
check "the saved theme keeps its stylesheet in the theme folders" "$(between MARK6 MARK7)" some
check "remove deletes the stylesheet with its theme" "$(between MARK7 MARK8)" none
exit $fail
