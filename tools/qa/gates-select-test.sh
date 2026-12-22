#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/qa/gates-select-test.sh -- a change to one app program pulls no kernel, driver or WLAN VM gate, and the quick
# tier stays small. Counter-proofs: a module every program imports, and a driver change, still pull them.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/summary.sh
summary_begin QASELECT
trap 'summary_guard' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }

# gate names that only exercise the kernel, a driver or the radio
FOREIGN='^(bt|manypci|ps2burst|smpload|tpm|toctousmp|usbeth|usbexfat|wlanctl|multicore|smp|net|wlan|ofs3|kernel)$'
pick() { echo "$2" | python3 -I tools/qa/gates-select.py --level "$1"; }

app=$(pick full kernel/user/powermon.fi)
hits=$(grep -cE "$FOREIGN" <<<"$app")
[ "$hits" = 0 ] && ok "app change: no kernel, driver or WLAN gate" || bad "app change pulls $hits of them"
grep -qx smoke-desktop <<<"$app" && ok "app change: the desktop smoke still runs before a merge" \
    || bad "app change lost smoke-desktop"
quick=$(pick quick kernel/user/powermon.fi)
grep -qx smoke <<<"$quick" && ! grep -qE '^smoke-(desktop|k15|ps2)$' <<<"$quick" \
    && ok "quick tier: one boot, no broad smoke" || bad "quick tier still boots the broad smokes"

shared=$(pick full kernel/user/ulib.fi)
[ "$(grep -cE "$FOREIGN" <<<"$shared")" -gt 0 ] && ok "counter-proof: a shared module keeps them" \
    || bad "counter-proof: a change to ulib selects none of them"
driver=$(pick full kernel/drv/usb/xhci.fi)
[ -n "$driver" ] && [ "$driver" != "$app" ] && ok "counter-proof: a driver change selects its own set" \
    || bad "counter-proof: a driver change selects nothing of its own"
desk=$(printf 'kernel/user/taskbar.fi\nkernel/ui/wm.fi\n' | python3 -I tools/qa/gates-select.py --level full)
grep -qx desktop <<<"$desk" && ! grep -qx smoke-desktop <<<"$desk" \
    && ok "the full desktop gate replaces its smoke" || bad "desktop runs twice or not at all"
summary_emit "$pass" "$fail"
[ "$fail" -eq 0 ]
