# SPDX-License-Identifier: GPL-2.0-only
# Input builder + expectation for the full-table case of tools/wlan/scanfmt.fi (lib/wlan/connect.fi MAX_NETZE).
#   scantable_ref.py <in.txt> <expect.txt>
# 20 networks arrive weakest first, then the user's own network "HoloG" at -70 (stronger than the 4 weakest,
# weaker than the rest) and a hidden-weak one at -95 (weaker than every kept entry: refused).
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from scanfmt_ref import mgmt_beacon

TABLE = 16


def bssid(i):
    return bytes([2, 0, 0, 0, 1, i])


def main():
    inp, exp = sys.argv[1:3]
    nets = [("net%02d" % i, -90 + 2 * i) for i in range(20)]            # net00 -90 .. net19 -52
    nets.append(("HoloG", -70))
    nets.append(("toofar", -95))
    lines = []
    for i, (name, rssi) in enumerate(nets):
        lines.append("%d %s" % (rssi, mgmt_beacon(name.encode(), 1 + i % 11, 0x0001, bssid=bssid(i)).hex()))
    kept = sorted(nets, key=lambda n: -n[1])[:TABLE]
    # the table keeps arrival order of the survivors: replaced slots are reused in place
    slots = []
    for name, rssi in nets:
        if len(slots) < TABLE:
            slots.append((name, rssi))
        else:
            weakest = min(range(TABLE), key=lambda k: slots[k][1])
            if rssi > slots[weakest][1]:
                slots[weakest] = (name, rssi)
    assert sorted(slots) == sorted(kept)
    expect = ["%s ch=%d sec=open rssi=%d" % (n, 1 + [m for m, _ in nets].index(n) % 11, r) for n, r in slots]
    open(inp, "w").write("\n".join(lines) + "\n")
    open(exp, "w").write("\n".join(expect) + "\n")


main()
