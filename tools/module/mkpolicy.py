#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
import argparse
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
MAX_KEYS = 4
MAX_FLOOR = 64
# profile -> (trusted-keys file, test build). Only test builds honour drvstore testmode=1.
PROFILES = {
    "release": ("keys.release", False),
    "transition": ("keys.transition", False),
    "test": ("keys.test", True),
}
REVOKED_KEYS = os.path.join(HERE, "keys.revoked")


def read_hex_lines(path, width, limit, what):
    items = []
    for raw in open(path).read().splitlines():
        line = raw.split("#", 1)[0].strip().lower()
        if not line:
            continue
        if not re.fullmatch(r"[0-9a-f]{%d}" % width, line):
            sys.exit("mkpolicy: bad %s line in %s: %r" % (what, path, raw))
        if line in items:
            sys.exit("mkpolicy: duplicate %s in %s" % (what, path))
        items.append(line)
    if len(items) > limit:
        sys.exit("mkpolicy: at most %d %s entries" % (limit, what))
    return items


def refuse_revoked(keys):
    revoked = read_hex_lines(REVOKED_KEYS, 64, 64, "revoked key")
    bad = [k for k in keys if k in revoked]
    if bad:
        sys.exit("mkpolicy: release policy lists revoked key %s" % bad[0])


def render(keys, floor, test_build):
    kh = "".join(keys)
    fh = "".join(floor)
    out = []
    out.append("// SPDX-License-Identifier: GPL-2.0-only")
    out.append("profile kernel")
    out.append("")
    out.append("export { KEYS_N, FLOOR_N, TEST_BUILD, key_char, floor_char }")
    out.append("")
    out.append("// true only in test-profile kernels: enables drvstore testmode=1")
    out.append("const TEST_BUILD: bool = %s" % ("true" if test_build else "false"))
    out.append("")
    out.append("const KEYS_N: u64 = %d" % len(keys))
    out.append("const FLOOR_N: u64 = %d" % len(floor))
    out.append("")
    out.append('static mut KEYS_HEX: [u8; %d] = "%s\\0"' % (len(kh) + 1, kh))
    out.append('static mut FLOOR_HEX: [u8; %d] = "%s\\0"' % (len(fh) + 1, fh))
    out.append("")
    out.append("fn key_char(i: u64) -> u64 {")
    out.append("    return KEYS_HEX[i as usize] as u64")
    out.append("}")
    out.append("")
    out.append("fn floor_char(i: u64) -> u64 {")
    out.append("    return FLOOR_HEX[i as usize] as u64")
    out.append("}")
    out.append("")
    return "\n".join(out)


def main(argv):
    ap = argparse.ArgumentParser()
    ap.add_argument("out")
    ap.add_argument("--profile", choices=sorted(PROFILES), default="release")
    ap.add_argument("--keys", help="override the profile's trusted-keys file")
    ap.add_argument("--floor", default=os.path.join(HERE, "banfloor.txt"))
    ap.add_argument("--check", action="store_true")
    a = ap.parse_args(argv)
    keys_name, test_build = PROFILES[a.profile]
    keys = read_hex_lines(a.keys or os.path.join(HERE, keys_name), 64, MAX_KEYS, "key")
    if not keys:
        sys.exit("mkpolicy: no trusted key")
    if a.profile == "release":
        refuse_revoked(keys)
    floor = read_hex_lines(a.floor, 128, MAX_FLOOR, "floor")
    text = render(keys, floor, test_build)
    if a.check:
        cur = open(a.out).read() if os.path.exists(a.out) else ""
        if cur != text:
            sys.exit("mkpolicy: %s is stale" % a.out)
        print("mkpolicy: %s up to date" % a.out)
        return 0
    open(a.out, "w").write(text)
    print("mkpolicy: %s profile, %d keys, %d floor entries -> %s"
          % (a.profile, len(keys), len(floor), a.out))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
