#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Decode iwlwifi LINK_CONFIG_CMD hex dumps ("link cmd:" klog lines, patch 0002) into named fields.

    /bin/grep lkpi /proc/klog > klog.txt; python3 tools/lkpi80211/linkcmd.py < klog.txt
"""
import struct
import sys

MARKER = "link cmd: "
CMD_BYTES = 208
AC_COUNT = 5
AC_OFFSET = 60
AC_BYTES = 8
SCALAR_FIELDS = (
    ("action", 0), ("link_id", 4), ("mac_id", 8), ("phy_id", 12), ("modify_mask", 24), ("active", 28),
    ("listen_lmac", 32), ("cck_rates", 36), ("ofdm_rates", 40), ("cck_short_preamble", 44),
    ("short_slot", 48), ("protection_flags", 52), ("qos_flags", 56), ("bi", 136), ("dtim_interval", 140),
    ("flags", 148), ("flags_mask", 152),
)


def collect(lines):
    data = bytearray()
    for line in lines:
        at = line.find(MARKER)
        if at < 0:
            continue
        data.extend(bytes.fromhex(line[at + len(MARKER):].strip()))
    return [bytes(data[i:i + CMD_BYTES]) for i in range(0, len(data) - CMD_BYTES + 1, CMD_BYTES)]


def decode(cmd):
    fields = {name: struct.unpack_from("<I", cmd, off)[0] for name, off in SCALAR_FIELDS}
    fields["local_link_addr"] = cmd[16:22].hex(":")
    fields["spec_link_id"] = cmd[166]
    for ac in range(AC_COUNT):
        cw_min, cw_max, aifsn, fifos, txop = struct.unpack_from("<HHBBH", cmd, AC_OFFSET + ac * AC_BYTES)
        fields["ac%d" % ac] = "cw=%d/%d aifsn=%d fifos=0x%x txop=%d" % (cw_min, cw_max, aifsn, fifos, txop)
    return fields


def main():
    cmds = collect(sys.stdin)
    if not cmds:
        print("linkcmd: no complete '%s' dump found" % MARKER.strip(), file=sys.stderr)
        return 1
    for i, cmd in enumerate(cmds):
        print("cmd %d: " % i + " ".join("%s=%s" % kv for kv in decode(cmd).items()))
    return 0


if __name__ == "__main__":
    sys.exit(main())
