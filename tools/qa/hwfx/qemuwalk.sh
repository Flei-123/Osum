#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Opens every preinstalled app from the start menu on a built stick in QEMU and keeps one photo per app.
# Usage: bash tools/qa/hwfx/qemuwalk.sh <osum-usb.img> <out dir> ["app app ..."]
# Stand-in for appwalk.py when the real devices are unreachable; reuses the boot/photo driver of gate `stdapps`.
set -uo pipefail
cd "$(dirname "$0")/../../.."
stick=${1:?stick image}; out=${2:?out dir}
apps=${3:-"explorer settings store taskmgr terminal trashbin editor pdfview vplay calc disks viewer camera certus charmap devmgr vault"}
. tools/stdapps/boot.sh
stdapps_boot_and_open "$stick" "$out" "$apps"
for f in "$out"/*.ppm; do ffmpeg -loglevel error -y -i "$f" "${f%.ppm}.png" && rm -f "$f"; done
