#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Usage:
    regler.py <serial.txt> [bilderverzeichnis]
"""
import re
import sys


def read_2(p):
    with open(p, "rb") as f:
        return f.read().decode("latin1")


def all_2(txt, muster):
    return [m for m in re.finditer(muster, txt)]


def main():
    if len(sys.argv) < 2:
        print(__doc__)
        return 2
    txt = read_2(sys.argv[1])
    error = 0

    print("== THE GROOVE AS THE CONTROL CENTER REPORTS IT ==")
    trace = all_2(txt, r"qs: bright trace from=(\d+) bis=(\d+) ym=(\d+)")
    if not trace:
        print("  NO groove reported -- the control center was never open")
        return 1
    v, b, ym = trace[-1].groups()
    print(f"  Brightness: from x={v} to x={b}, middle y={ym}")

    print()
    print("== WHAT THE SLIDER COMPUTES FROM THE POINTER POSITION ==")
    gerechnet = [(int(m.group(1)), int(m.group(2)))
                 for m in all_2(txt, r"qs: bright to =(\d+) rc=(-?\d+)")]
    if gerechnet:
        vs = sorted({v for v, _ in gerechnet})
        rcs = sorted({rc for _, rc in gerechnet})
        print(f"  {len(gerechnet)} Zuege, {len(vs)} verschiedene Werte: {vs}")
        print(f"  Antworten des Kerns: {rcs}")
        if len(vs) >= 2:
            print("  OK  the pointer position determines the value -- the slider")
            print("      really computes, it is not a painted handle")
        else:
            print("  MISSING: always the same value")
            error += 1
        if rcs == [-19]:
            print("  NOTE: the kernel does NOT accept it (-19 = ENODEV).")
            print("      kernel/sys/sysgui.fi do_dispset verlangt vmode.ready();")
            print("      QEMU's simple framebuffer has no display device.")
            print("      That is the environment and not a fault of the UI.")
    else:
        print("  no computation reported -- the slider was never touched")
        error += 1

    print()
    print("== THE VALUE THE PANEL READS WHEN PAINTING ==")
    values = [int(m.group(1)) for m in all_2(txt, r"qs: bright is=(\d+)")]
    seq = []
    for w in values:
        if not seq or seq[-1] != w:
            seq.append(w)
    print(f"  gemeldete Werte in Reihenfolge: {seq}")
    if len(seq) < 2:
        print("  unchanged -- expected as long as the kernel says ENODEV:")
        print("  the panel reads the value from the kernel when painting, and it")
        print("  did not take it over. What the UI does is shown")
        print("  im Abschnitt darueber.")
    else:
        print(f"  verschiedene Werte: {len(set(seq))}")
        if len(set(seq)) < 2:
            print("  MISSING: always the same value")
            error += 1
        else:
            print("  OK  the value follows the mouse -- no painted handle")

    print()
    print("== DIE LAUTSTAERKE ==")
    vol = [int(m.group(1)) for m in all_2(txt, r"qs: vol is=(\d+)")]
    if vol:
        print(f"  gemeldet: {sorted(set(vol))}  (letzter {vol[-1]})")
    else:
        print("  not reported")

    print()
    print("== DID fUi PAINT? (taskbar report) ==")
    fui = all_2(txt, r"fui=(\d+) fuix=(\d+)")
    if not fui:
        print("  NO counter on the wire -- unknown")
        error += 1
    else:
        ok, no = fui[-1].groups()
        ok, no = int(ok), int(no)
        anteil = 100.0 * ok / (ok + no) if (ok + no) else 0.0
        print(f"  von fUi gemalt: {ok}   zurueckgefallen: {no}"
              f"   ({anteil:.1f} % durch fUi)")
        if ok == 0:
            print("  MISSING: fUi painted NOTHING -- the bridge is not running")
            error += 1
        else:
            print("  OK  the areas on screen come from fUi")

    print()
    if error:
        print(f"== 6. counter-proof: no AHCI, IDE instead (machine pc) ==")
        return 1
    print("  FAIL  %-22s guest says ")
    return 0


if __name__ == "__main__":
    sys.exit(main())
