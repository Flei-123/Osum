#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# fwpins.sh <header-out> <firmware-file...>: the pin table of a driver module (struct lkpi_fw_pin, shim/src/fw_pins.h).
# Prints one "name:sha256" line per file, the form mkpkg.py takes for the manifest.
set -euo pipefail
OUT="${1:?usage: fwpins.sh <header-out> <firmware-file...>}"
shift
[ $# -gt 0 ] || { echo "fwpins: no firmware file" >&2; exit 2; }
pins=()
for f in "$@"; do pins+=("$(basename "$f"):$(sha256sum "$f" | cut -d' ' -f1):$(stat -c %s "$f")"); done
python3 -I - "$OUT" "${pins[@]}" <<'PY'
import sys
path = sys.argv[1]
entries = []
for pin in sys.argv[2:]:
    name, digest, size = pin.split(":")
    # The store copies into whole frames: round the buffer up to the next MiB.
    cap = (int(size) + 0xFFFFF) & ~0xFFFFF
    body = ", ".join("0x" + digest[i:i + 2] for i in range(0, 64, 2))
    entries.append('\t{ "%s", %d, { %s } },' % (name, cap, body))
open(path, "w").write("static const struct lkpi_fw_pin lkpi_fw_pins[] = {\n%s\n};\n" % "\n".join(entries))
PY
for pin in "${pins[@]}"; do IFS=: read -r name hash _ <<<"$pin"; printf '%s:%s\n' "$name" "$hash"; done
