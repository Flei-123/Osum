#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/appdesktop/build.sh <outdir> <app spec>... -- full ODB=1 system image that also carries the given Linux apps
# (specs from tools/linuxapps/prep-firefox.sh or tools/vscodium/prep.sh). Result: <outdir>/img/osum-usb.img
#   /root/jarvis/bin/heavy bash tools/appdesktop/build.sh <out> <wd>/fxrun/spec.txt <vsc-wd>/spec.txt
set -euo pipefail
: "${1:?usage: build.sh <outdir> <app spec>...}"
OUT=$(realpath -m "$1")
shift
SPECS=()
for s in "$@"; do SPECS+=("$(realpath "$s")"); done
cd "$(dirname "$0")/../.."
mkdir -p "$OUT"
cat > "$OUT/xfx.spec" <<EOS
/usr/share/xfx/@755
/usr/share/xfx/user.js=$PWD/assets/xfx/user.js@644
/usr/share/xfx/userChrome.css=$PWD/assets/xfx/userChrome.css@644
EOS
python3 -I tools/appdesktop/spec.py "$OUT/app.spec" "${SPECS[@]}" "$OUT/xfx.spec"
ODB=1 PARTTAB=mbr IMAGE_ID=appdesk ODB_TOKEN_FILE="${ODB_TOKEN_FILE:-/root/abbilder/odb.token}" \
    USBIMG_PROBE_SPECFILE="$OUT/app.spec" FS_INODES=${FS_INODES:-40000} bash tools/usbimg/build.sh "$OUT/img"
