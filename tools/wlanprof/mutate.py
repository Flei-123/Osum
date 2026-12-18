# SPDX-License-Identifier: GPL-2.0-only
"""Writes one mutant of the auto-connect lib into a copy of lib/: python3 -I mutate.py <name> <lib dir>."""
import sys

OLD_SSID_LEN = """    let l: u64 = fields_at(text, at, n) - at
"""
OLD_SSID_LEN_MUTANT = """    var l: u64 = 0
    while at + l < n && byte_at(text, at + l) != SPACE && byte_at(text, at + l) != NEWLINE {
        l = l + 1
    }
"""

# name -> (file, text to replace, replacement)
MUTANTS = {
    # ssid_len cut at the first blank, like before the fix: "HTLinn eap" never matched a saved profile
    "space": ("wlanprof/scanline.fi", OLD_SSID_LEN, OLD_SSID_LEN_MUTANT),
    # a failing configured network is never rotated away from
    "noskip": ("wlanprof/autopick.fi", "!(is_active && skip_active)", "true"),
    # a visible network after "network not seen" is not re-joined before the backoff ends
    "nokick": ("wlanprof/autopick.fi", "&& !kick_active", "&& true"),
    # the configured network gets no head start: any stronger saved network takes the link at once
    "nosticky": ("wlanprof/autopick.fi", "return rssi + ACTIVE_BONUS_DB", "return rssi"),
    # a join in flight is treated like a down link and gets interrupted
    # a passphrase row for an 802.1X network counts as a usable login (dead-end flyout)
    "nologin": ("wlanprof/profiles.fi", "return i == NONE || !eaprec.is_eap(i)", "return i == NONE"),
    "ignorestate": ("wlanprof/autopick.fi", "    return LINK_BUSY\n}\n\nfn no_net_rc", "    return LINK_DOWN\n}\n\nfn no_net_rc"),
}

name, lib = sys.argv[1], sys.argv[2]
rel, old, new = MUTANTS[name]
path = f"{lib}/{rel}"
text = open(path).read()
if old not in text:
    sys.exit(f"mutant {name}: pattern not found in {rel}")
open(path, "w").write(text.replace(old, new, 1))
