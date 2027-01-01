# SPDX-License-Identifier: GPL-2.0-only
"""The system image carries no foreign command line program (r162).

    python3 -I foreign_check.py <build dir> <repo dir> < specs   (one mkfs spec per line)

A file in a program directory must come out of the build directory or be a script of this repository; some names are
refused wherever their bytes come from, and so is a foreign C loader. Anything else belongs in a Store package.
"""
import os
import re
import sys

PROGRAM_DIRS = ("/bin/", "/sbin/", "/usr/bin/", "/usr/sbin/", "/libexec/", "/usr/libexec/")
# Programs of other projects that a past image carried; a copy staged into the build directory stays foreign.
FOREIGN_NAMES = re.compile(r"^(busybox|curl|git(-.*)?|python[0-9.]*|tcc|g?make|strace|lua|sqlite3|bash|dash|toybox)$")
FOREIGN_LOADER = re.compile(r"^/lib(64)?/ld-(musl|linux)[^/]*$")
OWN_SCRIPTS = "assets/scripts"


def parse(spec):
    """(destination, host source or None)"""
    if "->" in spec:
        return spec.split("->")[0], None
    if "=" not in spec:
        return spec.split("@")[0], None
    destination, source = spec.split("=", 1)
    return destination, source.split("@")[0]


def inside(path, root):
    return os.path.realpath(path).startswith(os.path.realpath(root) + os.sep)


def problem(destination, source, build, repo):
    if FOREIGN_LOADER.match(destination):
        return "a foreign C loader"
    if not destination.startswith(PROGRAM_DIRS) or destination.endswith("/"):
        return None
    if FOREIGN_NAMES.match(os.path.basename(destination)):
        return "a foreign program"
    if source is not None and not inside(source, build) and not inside(source, os.path.join(repo, OWN_SCRIPTS)):
        return "a program that was not built from this tree"
    return None


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    build, repo = sys.argv[1], sys.argv[2]
    found = []
    for spec in sys.stdin.read().split():
        destination, source = parse(spec)
        why = problem(destination, source, build, repo)
        if why:
            found.append("%s is %s (%s)" % (destination, why, spec))
    for line in found:
        print("foreign_check: " + line, file=sys.stderr)
    sys.exit(1 if found else 0)


if __name__ == "__main__":
    main()
