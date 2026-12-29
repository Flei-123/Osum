#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/linuxapps/fxdrm/check.sh <workdir from prep-firefox.sh> -- does the Widevine module Mozilla currently points
# Firefox at resolve every symbol in our app root? Needs net. The module is only inspected, then deleted.
set -uo pipefail
ROOT=$(cd "${1:?workdir}/fx-root" && pwd)
D=$(mktemp -d); trap 'rm -rf "$D"' EXIT
MANIFEST=https://raw.githubusercontent.com/mozilla-firefox/firefox/main/toolkit/content/gmp-sources/widevinecdm.json
URL=$(curl -sfL --max-time 60 "$MANIFEST" | python3 -I -c '
import json, sys
for vendor in json.load(sys.stdin)["vendors"].values():
    platforms = vendor["platforms"]
    entry = platforms["Linux_x86_64-gcc3"]
    while "alias" in entry:
        entry = platforms[entry["alias"]]
    print(entry["mirrorUrls"][0])') || { echo "FAIL no module address from Mozilla"; exit 1; }
curl -sfL --max-time 300 -o "$D/module.crx3" "$URL" || { echo "FAIL download"; exit 1; }
unzip -q -o "$D/module.crx3" _platform_specific/linux_x64/libwidevinecdm.so -d "$D" 2>/dev/null
CDM=$D/_platform_specific/linux_x64/libwidevinecdm.so
[ -f "$CDM" ] || { echo "FAIL no module in the download"; exit 1; }
if grep -q 'gmp-widevinecdm' "$ROOT/usr/lib/firefox/browser/defaults/preferences/vendor.js"; then echo "FAIL vendor.js still hides Widevine"; exit 1; fi
# --list relocates without running the module; unresolved symbols show up as "Error" lines.
unresolved() { "$ROOT/lib/ld-musl-x86_64.so.1" --library-path "$1$ROOT/lib:$ROOT/usr/lib" --list "$CDM" 2>&1 | grep -c '^Error'; }
n=$(unresolved "")
[ "$n" -eq 0 ] || { echo "FAIL $n unresolved symbols in the Widevine module"; exit 1; }
echo "OK the Widevine module resolves in the app root"
# Counter-proof: with a loader name that does not carry the shim, the same test has to fail.
mkdir "$D/bare" && : > "$D/bare/empty.c" && cc -shared -nostdlib -o "$D/bare/ld-linux-x86-64.so.2" "$D/bare/empty.c"
[ "$(unresolved "$D/bare:")" -gt 0 ] || { echo "FAIL counter-proof stayed green"; exit 1; }
echo "OK counter-proof: without the shim the module does not resolve"
