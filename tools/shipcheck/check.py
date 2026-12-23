#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Every `/bin/<name>` the sources start must be a program the default image (and so the OTA feed) ships.

usage: check.py [--without <name>]...   --without drops a program from the shipped set (the gate's counter-probe)
Exit 0 = no unlisted gap, 1 = gaps (printed). known-gaps.tsv lists the accepted ones with a reason.
"""
import pathlib
import re
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
KNOWN_GAPS = pathlib.Path(__file__).resolve().parent / "known-gaps.tsv"
SOURCE_DIRS = ("kernel/user", "kernel/app", "lib")
REFERENCE = re.compile(rb'"/bin/([a-z0-9_.-]+)\\0')
# Names that are links or are built outside the program lists of build.sh.
BUILT_ELSEWHERE = ("firnc", "wayd", "xfxd", "osh")


def default_list(script, variable):
    match = re.search(r'^%s=\$\{%s:-"(.*?)"\}' % (variable, variable), script, re.M | re.S)
    if not match:
        raise SystemExit("shipcheck: no default %s list in tools/usbimg/build.sh" % variable)
    return match.group(1).replace("\\\n", " ").split()


def preset_programs():
    script = (". tools/usbimg/stdapps.sh; . tools/usbimg/presets.sh; echo $STANDARD_APPS; "
              "for p in $(preset_known); do preset_payload_progs $p; preset_payload_apps $p; "
              "preset_helper_progs $p; preset_helper_apps $p; done")
    out = subprocess.run(["bash", "-c", script], cwd=ROOT, capture_output=True, text=True, check=True)
    return out.stdout.split()


def shipped():
    build = (ROOT / "tools/usbimg/build.sh").read_text(encoding="utf-8", errors="replace")
    names = set(default_list(build, "PROGS")) | set(default_list(build, "APPS"))
    return names | set(preset_programs()) | set(BUILT_ELSEWHERE)


def references():
    found = {}
    for top in SOURCE_DIRS:
        for path in sorted((ROOT / top).rglob("*.fi")):
            for name in REFERENCE.findall(path.read_bytes()):
                found.setdefault(name.decode(), str(path.relative_to(ROOT)))
    return found


def known_gaps():
    rows = (line.split("\t") for line in KNOWN_GAPS.read_text(encoding="utf-8").splitlines())
    return {row[0] for row in rows if row[0] and not row[0].startswith("#")}


def main(argv):
    dropped = {argv[i + 1] for i, a in enumerate(argv[:-1]) if a == "--without"}
    have = shipped() - dropped
    # A program with its own build recipe exists only to be shipped.
    needed = {p.parent.name: str(p.relative_to(ROOT)) for p in (ROOT / "kernel/user").glob("*/build.sh")}
    needed.update(references())
    known = known_gaps()
    gaps = sorted(n for n in needed if n not in have and n not in known)
    for name in gaps:
        print("shipcheck: /bin/%s is used (%s) but not shipped by tools/usbimg/build.sh" % (name, needed[name]))
    stale = sorted(n for n in known if n in have or n not in needed)
    for name in stale:
        print("shipcheck: known-gaps.tsv lists %s, which is no longer a gap: remove the line" % name)
    print("shipcheck: %d referenced, %d shipped, %d gaps, %d stale" % (len(needed), len(have), len(gaps), len(stale)))
    return 1 if gaps or stale else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
