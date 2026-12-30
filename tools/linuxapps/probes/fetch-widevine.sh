#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/linuxapps/probes/fetch-widevine.sh <outdir> -- Google's Widevine module, pinned, laid out like Firefox installs it.
# A probe that waits for Firefox's own download depends on the network speed of the emulated card; this does not.
# The module is Google's property: it is only fetched for a test run and never committed or shipped.
set -euo pipefail
OUT=${1:?outdir}
VERSION=4.10.3112.0
URL=https://www.google.com/dl/release2/chrome_component/acqexsh26ysyu3zxeotqtsp63idq_4.10.3112.0/oimompecagnajdejgnnjijobebaeigek_4.10.3112.0_linux64_ad7kyx4q7wx7xknykmkbonbbmnwq.crx3
SHA512=4bc44f7e2010ff1dec995ab496702467ec02f45db2f4d977822be89e40043ee0dd75f3d777539ecf243617029bbe5b41a1171d293b2fa615ffeacf5cd7112f29
mkdir -p "$OUT"
D=$(mktemp -d)
trap 'rm -rf "$D"' EXIT
curl -sSf -m 300 -o "$D/module.crx3" "$URL"
echo "$SHA512  $D/module.crx3" | sha512sum -c --quiet
python3 -I - "$D/module.crx3" "$OUT" <<'PY'
import os, sys, zipfile
archive = zipfile.ZipFile(sys.argv[1])
for name in ('_platform_specific/linux_x64/libwidevinecdm.so', 'manifest.json'):
    with open(os.path.join(sys.argv[2], os.path.basename(name)), 'wb') as out:
        out.write(archive.read(name))
PY
echo "$VERSION" > "$OUT/version"
printf 'user_pref("media.gmp-widevinecdm.version", "%s");\nuser_pref("media.gmp-manager.updateEnabled", false);\n' "$VERSION" > "$OUT/prefs"
