#!/usr/bin/env bash
# The Linux counterpart of the OrientOS disk: the same Firefox root as an ext4 volume labelled "fxroot".
# usage: linux-image.sh <work> <prep-firefox workdir>
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
WORK=${1:?work directory}
FXWD=${2:?Firefox workdir}
[ -s "$WORK/linux.ext4" ] && exit 0
ROOT=$(mktemp -d "$WORK/root.XXXXXX")
trap 'rm -rf "$ROOT"' EXIT
cp -a "$FXWD/fx-root/." "$ROOT"
# linit.sh of the reference initrd runs /etc/fx-<name>.sh; the boot line asks for "cold".
install -m 755 "$HERE/guest.sh" "$ROOT/etc/fx-cold.sh"
mke2fs -q -F -t ext4 -d "$ROOT" -L fxroot "$WORK/linux.ext4" "${LINUX_SIZE:-1000M}"
