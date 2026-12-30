#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/kernel/recommit.sh KERNEL.elf HASH7 OUT.mb -- the same product kernel under another commit, so an update gate can
# see which of two kernels runs.
set -euo pipefail
ELF=${1:?usage: recommit.sh KERNEL.elf HASH7 OUT.mb}
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
python3 -I - "$ELF" "$2" "$W/kernel.elf" <<'PY'
import re
import sys

source, commit, target = sys.argv[1:]
if not re.fullmatch("[0-9a-f]{7}", commit):
    raise SystemExit("recommit: '%s' is not a 7-digit commit" % commit)
data = open(source, "rb").read()
found = re.search(rb"osum ([0-9a-f]{7})[+0-9a-f]", data)
if not found:
    raise SystemExit("recommit: no 'osum <commit>' in " + source)
open(target, "wb").write(data[:found.start(1)] + commit.encode() + data[found.end(1):])
PY
bash "$(dirname "$0")/pack.sh" "$W/kernel.elf" "$3"
