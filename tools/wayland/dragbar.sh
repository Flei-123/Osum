#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate: the drag icon of a Wayland client lies above the task bar while the button is held, with wayd under uid 1000
# and an app label (no window.float). Start through /root/jarvis/bin/heavy.
#   bash tools/wayland/dragbar.sh [<work dir>]
DRAGBAR_ONLY=1 exec bash "$(dirname "${BASH_SOURCE[0]}")/input.sh" "$@"
