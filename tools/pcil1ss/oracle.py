# SPDX-License-Identifier: GPL-2.0-only
"""Scenario driver for the lib/pcie/l1ss oracle. Usage: oracle.py <oracle binary>. Prints "  OK" / "  FAIL" lines.
Every answer must equal the model line; on top of that the scenarios assert what the plan has to mean."""
import os
import random
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import model as m  # noqa: E402

failures = 0


def check(cond, text):
    global failures
    if not cond:
        failures += 1
    print(("  OK    " if cond else "  FAIL  ") + text)


def run(binary, lines):
    p = subprocess.run([binary], input="\n".join(lines) + "\n", capture_output=True, text=True, timeout=60)
    return p.stdout.splitlines()


def cap(l12_pcipm=1, l11_pcipm=1, l12_aspm=1, l11_aspm=1, cm=0, scale=0, value=0):
    return l12_pcipm | l11_pcipm << 1 | l12_aspm << 2 | l11_aspm << 3 | 1 << 4 | cm << 8 | scale << 16 | value << 19


def fields(line):
    return {k: int(v) for k, v in (t.split("=") for t in line.split())}


def compare(binary, pairs, label):
    lines = ["P %d %d %d" % p for p in pairs]
    got = run(binary, lines)
    bad = [(p, g) for p, g in zip(pairs, got) if g != m.answer(*[p[0], p[1], bool(p[2])])]
    check(len(got) == len(pairs) and not bad, "%s: %d plans equal the model%s" % (label, len(pairs), "" if not bad else " (first diff %r)" % (bad[0],)))


def main(binary):
    rng = random.Random(20261218)
    # 1. The Tiger Lake PCH root port + a typical M.2 NVMe: cm 40 / 10 us, T_POWER_ON 40 us / 10 us.
    root, nvme = cap(cm=40, scale=0, value=20), cap(cm=10, scale=0, value=5)
    f = fields(run(binary, ["P %d %d 1" % (root, nvme)])[0])
    check(f["en"] == 0xF, "both ends L1.1 + L1.2 (ASPM + PCI-PM) enabled with LTR")
    check(f["thr_us"] == 6 + 40 + 40 and f["cm"] == 40, "threshold = 2 + 4 + common mode + T_POWER_ON of the slower end")
    check(f["c2"] == 20 << 3, "T_POWER_ON value 20 scale 0 written to control 2")
    check(((f["c1p"] >> 8) & 0xFF) == 40 and ((f["c1c"] >> 8) & 0xFF) == 0, "common mode restore time only on the parent")
    check(((f["c1p"] >> 29) & 7) == 2 and ((f["c1p"] >> 16) & 0x3FF) == 86000 >> 10, "86 us threshold = 83 * 1024 ns (scale 2)")
    # 1b. Real values read from the Surface Laptop 4 NVMe link 00:06.0 <-> 01:00.0 (18.12.2026, /proc/pcie l1ss line):
    # the SSD has no PCI-PM L1.1, so only the ASPM substates 0x5 are enabled; the device read back 0x40713c15 / 0x29 / 116 us.
    f = fields(run(binary, ["P %d %d 1" % (0x00292D3F, 0x00283C15)])[0])
    check(f["en"] == 0x5 and f["c2"] == 0x29 and f["thr_us"] == 116 and f["cm"] == 60, "Surface NVMe link: en=0x5 ctl2=0x29 thr_us=116 cm=60")
    # Bit 4 of control 1 is not owned by the plan (the device keeps it as read), so compare under the plan's mask.
    check(f["c1p"] == 0x40713C15 & f["m1p"], "Surface NVMe link: owned bits of parent control 1 equal the value read back from the device")
    # 2. Without LTR on the path L1.2 stays off, L1.1 stays on.
    f = fields(run(binary, ["P %d %d 0" % (root, nvme)])[0])
    check(f["en"] == 0b1010 and (f["c1p"] >> 16) == 0, "no LTR: L1.1 only, no threshold")
    # 3. One end without the substate: the intersection decides.
    f = fields(run(binary, ["P %d %d 1" % (root, cap(l12_aspm=0, l12_pcipm=0, value=5))])[0])
    check(f["en"] == 0b1010, "child has L1.1 only: no L1.2 bit")
    f = fields(run(binary, ["P %d 0 1" % root])[0])
    check(f["en"] == 0 and f["c1p"] == 0, "child without L1SS capability: nothing enabled")
    # 4. Reserved T_POWER_ON scale rules L1.2 out.
    f = fields(run(binary, ["P %d %d 1" % (cap(scale=3, value=3), nvme)])[0])
    check(f["en"] == 0b1010, "reserved T_POWER_ON scale: L1.1 only")
    # 5. Tie in T_POWER_ON takes the child end (Linux compares with >), values scale 1 and 2.
    a, b = cap(scale=0, value=10, cm=3), cap(scale=1, value=2, cm=7)
    f = fields(run(binary, ["P %d %d 1" % (a, b)])[0])
    check(f["thr_us"] == 6 + 7 + 20 and f["c2"] == (1 | 2 << 3), "T_POWER_ON ends equal at 20 us: child fields used")
    f = fields(run(binary, ["P %d %d 1" % (cap(scale=2, value=3), nvme)])[0])
    check(f["on"] == 300 and f["thr_us"] == 6 + 10 + 300, "scale 2 = 100 us steps")
    # 6. Threshold encoding at every scale boundary.
    edges = [0, 1, 2, 31, 32, 33, 1000, 1047, 1048, 33521, 33522, 1072693, 1072694, 1072695, 34000000, 40000000]
    got = run(binary, ["T %d" % e for e in edges])
    bad = [(e, g) for e, g in zip(edges, got) if g != "thr=%d " % m.encode(e)]
    check(len(got) == len(edges) and not bad, "threshold encoding equals the model at %d boundaries%s" % (len(edges), "" if not bad else " (%r)" % (bad[0],)))
    for e in edges:
        enc = int(run(binary, ["T %d" % e])[0].split("=")[1])
        scale, value = enc >> 10, enc & 0x3FF
        exact = value * m.THR_NS[scale] <= e * 1000 < (value + 1) * m.THR_NS[scale]
        saturated = e * 1000 > 0x3FF * m.THR_NS[5]
        if not (exact or saturated):
            check(False, "encoded %d us = scale %d value %d does not cover the time" % (e, scale, value))
            break
    else:
        check(True, "every encoded threshold is the smallest scale that holds the time")
    # 7. Random pairs, with and without LTR.
    pairs = []
    for _ in range(600):
        pc = rng.getrandbits(32) & 0x00FFFF1F
        cc = rng.getrandbits(32) & 0x00FFFF1F
        pairs.append((pc | 0x10, cc | 0x10, rng.randint(0, 1)))
    compare(binary, pairs, "random capability pairs")
    # 8. Semantic invariants over the same pairs.
    got = [fields(g) for g in run(binary, ["P %d %d %d" % p for p in pairs])]
    check(all(g["en"] & ~(p[0] & p[1]) == 0 for g, p in zip(got, pairs)), "enabled substates are a subset of both capabilities")
    check(all(g["en"] & 5 == 0 for g, p in zip(got, pairs) if not p[2]), "no L1.2 bit without LTR")
    check(all(((g["c1c"] >> 8) & 0xFF) == 0 for g in got), "child control 1 never carries the common mode time")
    print("L1SS ORACLE: %d failed" % failures)
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1]))
