# SPDX-License-Identifier: GPL-2.0-only
"""Fails when a crypto library builds a constant table inside a function."""
import re
import sys
from pathlib import Path

# firnc fills a local array literal element by element on every call.
DECL = re.compile(r"^\s+(?:let|var)\s+\w+:\s*\[\w+;\s*(\d+)\]\s*=\s*\[(?![^\]]*;)")
SMALLEST_TABLE = 16
FOLDERS = ("lib/crypto", "lib/std/crypto")


def findings(root):
    for folder in FOLDERS:
        for path in sorted((root / folder).glob("*.fi")):
            for number, line in enumerate(path.read_text().split("\n"), 1):
                match = DECL.match(line)
                if match and int(match.group(1)) >= SMALLEST_TABLE:
                    yield "%s:%d" % (path.relative_to(root), number)


def main():
    found = list(findings(Path(sys.argv[1])))
    if found:
        print("  FAIL  tables rebuilt per call (make them static): %s" % ", ".join(found))
        return 1
    print("  OK    no crypto table is rebuilt per call")
    return 0


if __name__ == "__main__":
    sys.exit(main())
