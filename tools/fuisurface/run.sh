#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
python3 -I tools/fuisurface/check.py --selftest || exit 1
python3 -I tools/fuisurface/check.py || exit 1
python3 -I tools/fuilayout/radii.py --selftest || exit 1
python3 -I tools/fuilayout/radii.py || exit 1
