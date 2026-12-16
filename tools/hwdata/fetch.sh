#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
SRC=${1:?usage: fetch.sh <empty-dir>}
PCI_SHA=ea61422d76add6c4746b8439d8f4e9c648539a7a366146db2732590a68eb1ca1
USB_SHA=c3d04520dbf4a2e02aa43753dff35d3acbe44900984dba2de9d7344d4fe281ee
curl -fsSL -o "$SRC/pci.ids" https://pci-ids.ucw.cz/v2.2/pci.ids
curl -fsSL -o "$SRC/usb.ids" http://www.linux-usb.org/usb.ids
[ "$(sha256sum "$SRC/pci.ids" | cut -d' ' -f1)" = "$PCI_SHA" ] || { echo "pci.ids upstream changed: update PCI_SHA after review"; exit 1; }
[ "$(sha256sum "$SRC/usb.ids" | cut -d' ' -f1)" = "$USB_SHA" ] || { echo "usb.ids upstream changed: update USB_SHA after review"; exit 1; }
python3 -I tools/hwdata/build.py "$SRC" assets/hwdata
(cd assets/hwdata && sha256sum pci.ids usb.ids acpi.ids > SHA256SUMS)
