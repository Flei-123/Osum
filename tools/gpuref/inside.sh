#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/gpuref/inside.sh -- runs a program of the Mesa reference (built by build.sh) inside its own root. The working directory is /work.
#   tools/gpuref/inside.sh <directory> brw_disasm --gen=tgl --input-path=/work/code.bin
set -euo pipefail
ROOT=${GPUREF:-/root/jarvis/data/gpuref}/root
[ -x "$ROOT/opt/ref/bin/brw_asm" ] || { echo "SKIP  no Mesa reference, build it with tools/gpuref/build.sh" >&2; exit 77; }
work=$(cd "$1" && pwd); shift
exec bwrap --bind "$ROOT" / --dev /dev --proc /proc --tmpfs /tmp --bind "$work" /work --chdir /work --unshare-pid --die-with-parent \
    --setenv PATH /opt/ref/bin:/usr/bin:/bin --setenv HOME /tmp "$@"
