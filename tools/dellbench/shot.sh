#!/usr/bin/env bash
set -u
. "$(dirname "$0")/lib.sh"

OUT=${1:-$RUN_DIR/shot.png}
PPM=$RUN_DIR/shot.ppm
vm_active || die "VM not running"
qmp screendump "{\"filename\":\"$PPM\"}" > /dev/null
python3 -I -c 'import sys; from PIL import Image; Image.open(sys.argv[1]).save(sys.argv[2])' "$PPM" "$OUT"
rm -f "$PPM"
echo "$OUT"
