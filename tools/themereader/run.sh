#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate: theme files have exactly one reader and writer, Firn's fui.themeio. Host only.
#
# Usage:  bash tools/themereader/run.sh
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
export FIRNLIB="$ROOT/lib"
TMPD=$(mktemp -d)
trap 'rm -rf "$TMPD"' EXIT

pass=0
fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }

# Each rule prints the offending lines; silence is a pass. $1 = tree to judge.

# A second reader has to know where theme files live.
rule_folders() {
    grep -rnaE '"/etc/themes(\.local)?/?(\\0)?"' "$1/kernel" "$1/lib" --include=*.fi 2>/dev/null \
        | grep -vE "^$1/(kernel/user/themebook/folders\.fi|lib/fui/themeio/)" \
        | grep -vE '^[^:]+:[0-9]+: *//'
}

# A second reader has to name the settings of a theme. The listed files write or read /etc/theme.conf,
# the running look, not theme files.
rule_keys() {
    grep -rnaE '"(\\n)?(taskbar_alpha|taskbar_blur|window_alpha)=?(\\0)*"' "$1/kernel" --include=*.fi 2>/dev/null \
        | grep -vE "^$1/kernel/user/(themebook/|uitheme/thengine\.fi|settings/setcore\.fi)"
}

# The formats and the reader from before.
rule_leftovers() {
    ls "$1"/assets/themes/*.preset "$1"/kernel/user/template.fi 2>/dev/null
    # `$(old ...)` reads a file of an earlier commit, for a counter-proof
    grep -rnE 'assets/themes/[^ ]*\.preset' "$1/tools" 2>/dev/null \
        | grep -v "^$1/tools/themereader/" | grep -vF '$(old '
}

RULES="folders keys leftovers"

echo "== 1. one reader =="
for r in $RULES; do
    found=$("rule_$r" "$ROOT")
    if [ -z "$found" ]; then ok "rule $r"; else bad "rule $r"; printf '%s\n' "$found" | head -10; fi
done

echo "== 2. counter-proof: a second reader turns every rule red =="
mkdir -p "$TMPD/kernel/user" "$TMPD/assets/themes" "$TMPD/tools" "$TMPD/lib"
printf 'static mut d: [u8; 13] = "/etc/themes/\\0"\nvar k: [u8; 14] = "taskbar_blur\\0"\n' \
    > "$TMPD/kernel/user/template.fi"
: > "$TMPD/assets/themes/old.preset"
for r in $RULES; do
    if [ -n "$("rule_$r" "$TMPD")" ]; then ok "rule $r sees it"; else bad "rule $r is blind"; fi
done

echo "== 3. the shipped themes pass the reader =="
. tools/lib/firnenv.sh
. tools/themebook/themefield.sh
if TT=$(theme_tool); then
    n=0
    for t in assets/themes/*.theme; do
        n=$((n+1))
        "$TT" check "$t" assets/schemes > /dev/null 2>&1 || bad "$t refused or its app colours differ from its schemes"
    done
    [ "$n" -ge 10 ] && ok "$n shipped themes checked" || bad "only $n shipped themes"
    printf 'format = 1\nname = Evil\ncommand = sh\n' > "$TMPD/evil.theme"
    if "$TT" preset "$TMPD/evil.theme" > /dev/null 2>&1; then bad "an unknown key was accepted"; else ok "an unknown key is refused"; fi
else
    bad "themetool does not build"
fi

echo
echo "themereader: $pass ok, $fail failed"
[ "$fail" -eq 0 ]
