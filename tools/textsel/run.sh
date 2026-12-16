#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
OUT=$(mktemp -d)
trap 'rm -rf "$OUT"' EXIT
IMAGE=${1:-}
if [ -z "$IMAGE" ]; then
    . tools/lib/firnenv.sh
    ( export ODB=1 DEVTOOLS=1 PARTTAB=mbr IMAGE_PROFILE=test JARVIS_DEVICE_KEY=/root/abbilder/vm-device.key \
             JARVIS_CONF=assets/jarvis/permissions-dev.conf IMAGE_ID="textsel-$$" TMPDIR="$OUT"
      bash tools/usbimg/build.sh "$OUT/img" > "$OUT/build.log" 2>&1 ) || { tail -15 "$OUT/build.log"; echo "  FAIL  ODB=1 image build"; exit 1; }
    IMAGE=$(ls "$OUT"/img/*-usb.img | head -1)
fi
python3 -I tools/textsel/drive.py "$IMAGE" "$OUT"
