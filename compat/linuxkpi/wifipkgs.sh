#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail
cd "$(dirname "$0")/../.."
OUT="${1:?usage: wifipkgs.sh <output-dir>}"
bash compat/linuxkpi/iwlpkg-qu.sh "$OUT"
bash compat/linuxkpi/rtwpkg.sh "$OUT"
