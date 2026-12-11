#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Default apps every image ships next to the system tools (Windows 11 style). Sourced by build.sh
# and by tools/stdapps/run.sh, so the image and the gate agree on one list.
# Each entry is a program in /bin plus an assets/apps/<name>.osp bundle that starts it.
# Already shipped by the base PROGS list: explorer settings store taskmgr term trashbin nedit pdfview vplay snip.
# Not shipped: paint (no app exists yet), camera (app not merged yet), Linux apps (store only).
STANDARD_APPS="calc viewer disks"
