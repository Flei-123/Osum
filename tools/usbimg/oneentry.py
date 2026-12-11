#!/usr/bin/env python3
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "bootloader"))
import menucfg  # noqa: E402


def main(argv):
    src, dst, wanted = argv[1:4]
    _, entries = menucfg.load(src)
    hits = [e for e in entries if wanted in menucfg.title(e)]
    if not hits:
        sys.stderr.write("oneentry: no entry with %r\n" % wanted)
        return 1
    menucfg.save(dst, ["timeout 0", "default 1"], hits[:1])
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
