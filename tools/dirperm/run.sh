#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/dirperm/run.sh -- uid 1000 cannot add, remove or rename entries of a directory it may not write.
#
#   /root/jarvis/bin/heavy bash tools/dirperm/run.sh
#
# tools/unterbau/t_dirperm.c on this kernel, then the counter-proof on the kernel from before the check (the
# pinned lines of tools/unterbau/fixed.txt must NOT pass there).
set -uo pipefail
cd "$(dirname "$0")/../.."
exec env ONLY=t_dirperm STONES= STONES_NET=0 OLDKERNEL=1 OLDREF=f13480d98 bash tools/unterbau/run.sh
