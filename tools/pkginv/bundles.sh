#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# bundles.sh <mkfs listing> [preset package...] -- app bundles of a built image, preinstalled packages left out.
set -euo pipefail
list=${1:?usage: bundles.sh <mkfs listing> [preset package...]}
shift
grep -oE '^/apps/[^/ ]+\.osp/INFO ' "$list" | sed -E 's#^/apps/(.*)\.osp/INFO $#\1#' \
    | grep -vxF -f <(printf '%s\n' "$@" "-") || true
