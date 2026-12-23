#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Static checks of the snipping tool: one program, one capture path, one launch path.
# usage: tools/snip/rules.sh [<tree>]   (default: this checkout; the gate also runs it on a mutated copy)
set -uo pipefail
cd "${1:-$(dirname "$0")/../..}" || exit 2

fail=0
ok()  { printf '  OK    %s\n' "$1"; }
bad() { fail=1; printf '  FAIL  %s\n' "$1"; }
none() { # <label> <matches>
    if [ -z "$2" ]; then ok "$1"; else bad "$1: $(echo "$2" | head -3 | tr '\n' ' ')"; fi
}

none "no second snip program or capture module (snipt, snipgrab, snipsave)" \
    "$(ls kernel/user/snipt.fi kernel/user/snipgrab.fi kernel/user/snipsave.fi 2>/dev/null)"
none "nothing names /bin/snipt" \
    "$(grep -rl 'bin/snipt' kernel lib assets tools/usbimg tools/store 2>/dev/null)"
OPENERS=$(grep -l '/dev/fb' kernel/user/snip.fi kernel/user/snip/*.fi 2>/dev/null)
if [ "$OPENERS" = kernel/user/snip/snipcap.fi ]; then
    ok "one capture path (/dev/fb only in snipcap.fi)"
else
    bad "/dev/fb in the snipping tool: $OPENERS"
fi
none "other programs start the tool only through sniplaunch" \
    "$(grep -al '"/bin/snip\\0"\|"/apps/snip.osp/start\\0"' kernel/user/*.fi kernel/user/*/*.fi 2>/dev/null \
        | grep -v '^kernel/user/snip/sniplaunch.fi$')"
none "no direct draw calls outside fuiscene" \
    "$(grep -l 'uidraw\.\(px\|rect\|rrect\|frame\|hline\|vline\|text\|glyph\|blit\)(' kernel/user/snip/*.fi 2>/dev/null)"
exit $fail
