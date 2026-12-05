#!/usr/bin/env bash
set -uo pipefail
cd "$(dirname "$0")/../.."
python3 -I tools/radius/ratchet.py check || exit 1
python3 -I tools/radius/ratchet.py selftest
