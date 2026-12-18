#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Which i915 ioctls do Mesa's Intel drivers (src/intel, iris) issue that the pinned Linux uAPI header does not define?

usage: uapicheck.py <mesa tarball> <linux i915_drm.h>
Prints "used N missing M" and one "missing <name>" line each; exit 1 when something is missing. The kernel side
(i915 from the pinned 6.12.101 tree on linuxkpi) can only serve what its own header defines.
"""
import re
import sys
import tarfile

IOCTL = re.compile(rb"\bDRM_IOCTL_I915_[A-Z0-9_]+\b")
DEFINE = re.compile(rb"#\s*define\s+(DRM_IOCTL_I915_[A-Z0-9_]+)")
MESA_DIRS = ("src/intel/", "src/gallium/drivers/iris/", "src/gallium/winsys/iris/")
# Debug shims and tools print ioctl names in strings; they never issue them.
SKIP_DIRS = ("src/intel/tools/",)


def used_ioctls(tarball):
    """(names used in the driver sources, names Mesa defines itself: those are not the kernel's business)"""
    names, own = set(), set()
    with tarfile.open(tarball) as tar:
        for member in tar:
            rel = member.name.split("/", 1)[-1]
            if member.isfile() and rel.startswith(MESA_DIRS) and not rel.startswith(SKIP_DIRS) \
                    and rel.endswith((".c", ".cpp", ".h")):
                text = tar.extractfile(member).read()
                names.update(m.group(0).decode() for m in IOCTL.finditer(text))
                own.update(m.group(1).decode() for m in DEFINE.finditer(text))
    return names, own


def main():
    tarball, header = sys.argv[1:3]
    defined = {m.group(1).decode() for m in DEFINE.finditer(open(header, "rb").read())}
    used, own = used_ioctls(tarball)
    missing = sorted(used - defined - own)
    print("used %d missing %d" % (len(used), len(missing)))
    for name in missing:
        print("missing", name)
    return 1 if missing else 0


if __name__ == "__main__":
    sys.exit(main())
