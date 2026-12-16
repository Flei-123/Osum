#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
cd "$(dirname "$0")/../.." || exit 1
exec env DMABUF_KARGS="${DMABUF_KARGS:-gfx disp wm wmdauer wmshell osum vfs bus}" bash tools/wayland/dmabuf.sh "$@"
