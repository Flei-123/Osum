#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/linuxapps/fxfonts/check.sh <fx-root> -- fontconfig of the Firefox root resolves sans-serif to Osum Sans
# keeps DejaVu as fallback and covers Chinese, Japanese and Korean text (font-droid-nonlatin must be in the root). Works on a copy of etc/fonts + usr/share/fonts, the root itself stays untouched.
# Counter-proof: without install.sh the same query answers DejaVu.
set -uo pipefail
FXROOT=${1:?fx-root}
HERE=$(cd "$(dirname "$0")" && pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); echo "  OK    $1"; }
bad() { fail=$((fail+1)); echo "  FAIL  $1"; }

query() { # <root-copy> <pattern> -> "family|style"
    bwrap --ro-bind "$FXROOT" / --ro-bind "$1/etc/fonts" /etc/fonts --ro-bind "$1/usr/share/fonts" /usr/share/fonts \
        --proc /proc --dev /dev --tmpfs /tmp --tmpfs /var/cache --setenv HOME /tmp --setenv FONTCONFIG_FILE /etc/fonts/fonts.conf \
        /usr/bin/fc-match -f "%{family[0]}|%{style[0]}" "$2" 2>/dev/null
}
for v in plain osum; do
    mkdir -p "$T/$v/etc" "$T/$v/usr/share"
    cp -a "$FXROOT/etc/fonts" "$T/$v/etc/fonts"; cp -a "$FXROOT/usr/share/fonts" "$T/$v/usr/share/fonts"
done
rm -rf "$T/plain/usr/share/fonts/osum-sans" "$T/plain/etc/fonts/local.conf"
bash "$HERE/install.sh" "$T/osum"

[ "$(query "$T/osum" sans-serif)" = "Osum Sans|Regular" ] && ok "sans-serif -> Osum Sans Regular" || bad "sans-serif -> $(query "$T/osum" sans-serif)"
[ "$(query "$T/osum" system-ui)" = "Osum Sans|Regular" ] && ok "system-ui -> Osum Sans Regular" || bad "system-ui -> $(query "$T/osum" system-ui)"
q=$(query "$T/osum" "sans-serif:weight=semibold"); case "$q" in "Osum Sans"*) ok "semibold -> $q";; *) bad "semibold -> $q";; esac
q=$(query "$T/osum" "DejaVu Sans"); case "$q" in "DejaVu Sans"*) ok "DejaVu Sans stays addressable (fallback)";; *) bad "DejaVu lost: $q";; esac
q=$(query "$T/plain" sans-serif); case "$q" in "DejaVu"*) ok "counter-proof: without install.sh sans-serif -> $q";; *) bad "counter-proof: unexpected $q";; esac
# one character per script: a font must really hold it, else Firefox draws a box
covers() { # <root-copy> <hex codepoint>
    [ -n "$(bwrap --ro-bind "$FXROOT" / --ro-bind "$1/etc/fonts" /etc/fonts --ro-bind "$1/usr/share/fonts" /usr/share/fonts \
        --proc /proc --dev /dev --tmpfs /tmp --tmpfs /var/cache --setenv HOME /tmp --setenv FONTCONFIG_FILE /etc/fonts/fonts.conf \
        /usr/bin/fc-list ":charset=$2" family)" ]
}
mkdir -p "$T/nocjk/etc" "$T/nocjk/usr/share"
cp -a "$T/osum/etc/fonts" "$T/nocjk/etc/fonts"; cp -a "$T/osum/usr/share/fonts" "$T/nocjk/usr/share/fonts"
rm -rf "$T/nocjk/usr/share/fonts/droid-nonlatin"
for pair in 4e2d:chinese-simplified 9ad4:chinese-traditional 306e:japanese-kana d55c:korean-hangul; do
    covers "$T/osum" "${pair%%:*}" && ok "${pair#*:} has a font" || bad "${pair#*:} would show boxes"
    covers "$T/nocjk" "${pair%%:*}" && bad "counter-proof: ${pair#*:} covered without the CJK font" || ok "counter-proof: ${pair#*:} uncovered without the CJK font"
done
echo "fxfonts: pass=$pass fail=$fail"; [ "$fail" = 0 ]
