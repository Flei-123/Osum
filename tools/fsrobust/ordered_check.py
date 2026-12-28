#!/usr/bin/env python3
"""ordered_check.py <image> <last fsync generation>

Checks the files of kernel/user/fsrord.fi after a kill and a journal replay.
One line "BEFUND ..." per broken promise; exit 1 if there is one.
"""
import sys

from check import BS, Image_2, mkfs

RECORD = 16
CHUNK = 4096
TAGS = {"over": b"O", "dur": b"D", "save": b"S", "victim": b"V", "fresh": b"F"}
# Files that must exist whatever the kill hit: they are never removed.
PERMANENT = ("over", "dur", "save")


def sector_generation(sector, tag):
    """Generation of one sector, or None if it is not wholly this file's data."""
    head = (sector[:RECORD] + bytes(RECORD))[:RECORD]
    if head[:1] != tag or not head[1:9].isdigit():
        return None
    record = head[:9] + b"......\n"
    expected = (record * (len(sector) // RECORD + 1))[:len(sector)]
    return int(head[1:9]) if sector == expected else None


def read_file(image, name):
    ino = image.finde("/o/" + name)
    if not ino:
        return None
    return bytes(image.read_2(ino, 0, image.ig(ino, mkfs.I_SIZE)))


def check_file(name, data, synced):
    # A file written in pieces repeats the pattern from CHUNK on, so sector
    # boundaries stay record boundaries.
    gens = []
    for at in range(0, len(data), BS):
        gen = sector_generation(data[at:at + BS], TAGS[name])
        if gen is None:
            return ["%s: sector %d holds foreign or unwritten data %r"
                    % (name, at // BS, data[at:at + RECORD])]
        gens.append(gen)
    if name in PERMANENT and len(data) < CHUNK:
        return ["%s: only %d bytes" % (name, len(data))]
    if name == "save" and len(set(gens)) != 1:
        return ["save: rename target mixes generations %s" % sorted(set(gens))]
    if name == "dur" and min(gens) < synced:
        return ["dur: generation %d after fsync of %d" % (min(gens), synced)]
    return []


def main(argv):
    if len(argv) != 3:
        print(__doc__)
        return 2
    image = Image_2(argv[1])
    findings = []
    seen = 0
    for name in TAGS:
        data = read_file(image, name)
        if data is None:
            if name in PERMANENT:
                findings.append("%s is missing" % name)
            continue
        seen += 1
        findings += check_file(name, data, int(argv[2]))
    print("ordered: files=%d findings=%d" % (seen, len(findings)))
    for finding in findings:
        print("  BEFUND " + finding)
    return 1 if findings else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
