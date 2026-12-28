#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Derive the pinned unit lists of the DRM ladders from a fetched `drmtree` (usage: mkunits.py <tree> <out-dir>).

The out dir also holds exceptions.txt (the justified exclusions of the driver ladders); the excluded units are written to
<ladder>.excluded with their reason so a review sees exactly what a ladder does not measure."""
import fnmatch
import os
import re
import sys

DRM = "drivers/gpu/drm"
# The Linux DRM core itself: compiled as part of the shim runtime (LKPI_DRM_CORE_NAMES in flags.sh), so every ladder counts it as provided.
RUNTIME_UNITS = {"file", "ioctl", "gem", "prime", "syncobj", "drv", "vblank", "mode_config", "mode_object", "auth", "lease"}
# Not part of the helper layer: sysfs/debugfs/console glue, legacy UAPI, userspace-ABI compat.
SKIPPED_HELPERS = re.compile(r"drm_(sysfs|debugfs|debugfs_crc|ioc32|pci|agpsupport|trace_points|draw)\.c$|drm_(client|fb|fbdev|panic|legacy)")
# Every AMD driver directory that is linked into amdgpu.ko; no chip generation is filtered out (Boss decision 11.12.2026:
# i915 and amdgpu must run on any Intel/AMD hardware, the test machines are only the first run tests).
AMD_DIRS = ("amd/amdgpu", "amd/pm", "amd/display", "amd/amdkfd", "amd/acp", "amd/amdxcp")
I915_DIRS = ("i915",)
EXCEPTIONS = "exceptions.txt"


def load_exceptions(out):
    """Rows `<ladder> <glob on the tree-relative path> <reason>`: the only units a driver ladder leaves out."""
    rules = []
    for line in open(os.path.join(out, EXCEPTIONS)):
        line = line.strip()
        if line and not line.startswith("#"):
            ladder, glob, reason = line.split(None, 2)
            rules.append((ladder, glob, reason))
    return rules


def split(units, ladder, rules):
    kept, excluded = [], []
    for unit in units:
        why = next((reason for name, glob, reason in rules if name == ladder and fnmatch.fnmatch(unit, glob)), None)
        (excluded.append((unit, why)) if why else kept.append(unit))
    return kept, excluded


def sources(tree, root, recursive):
    base = os.path.join(tree, root)
    if not recursive:
        return sorted(os.path.join(root, f) for f in os.listdir(base) if f.endswith(".c"))
    found = []
    for dirpath, _, files in os.walk(base):
        found += [os.path.relpath(os.path.join(dirpath, f), tree) for f in files if f.endswith(".c")]
    return sorted(found)


def drmcore(tree):
    top = [u for u in sources(tree, DRM, False)
           if os.path.basename(u)[4:-2] not in RUNTIME_UNITS and not SKIPPED_HELPERS.search(u) and os.path.basename(u).startswith("drm_")]
    fences = ["drivers/dma-buf/" + n for n in ("dma-fence.c", "dma-fence-array.c", "dma-fence-chain.c", "dma-fence-unwrap.c", "dma-resv.c", "sync_file.c")]
    libs = ["lib/" + n for n in ("xarray.c", "idr.c", "rbtree.c", "list_sort.c")]
    # The buddy allocator lives outside drivers/gpu/drm in this tree (drm_buddy.c is only its printing wrapper).
    return fences + libs + ["drivers/gpu/buddy.c"] + top + sources(tree, DRM + "/scheduler", False) + sources(tree, DRM + "/ttm", False) + \
        sources(tree, DRM + "/display", False) + ["drivers/video/hdmi.c"]


def driver(tree, dirs, ladder, rules):
    units = []
    for d in dirs:
        units += sources(tree, DRM + "/" + d, True)
    return split(units, ladder, rules)


def fpu_units(tree):
    """The display units Kbuild compiles with CC_FLAGS_FPU (directly or through dml_ccflags / dml2_ccflags)."""
    display = DRM + "/amd/display"
    rule = re.compile(r"^CFLAGS_\$\(AMDDALPATH\)/(\S+?)(?:\.o)?\s*:=\s*\$\((?:dml2?_ccflags|CC_FLAGS_FPU)\)", re.M)
    found = set()
    for dirpath, _, files in os.walk(os.path.join(tree, display)):
        if "Makefile" in files:
            with open(os.path.join(dirpath, "Makefile")) as f:
                found.update("%s/%s.c" % (display, name) for name in rule.findall(f.read()))
    return sorted(u for u in found if os.path.isfile(os.path.join(tree, u)))


def main():
    tree, out = sys.argv[1], sys.argv[2]
    rules = load_exceptions(out)
    lists = (("drmcore", split(drmcore(tree), "drmcore", rules)), ("i915", driver(tree, I915_DIRS, "i915", rules)),
             ("amdgpu", driver(tree, AMD_DIRS, "amdgpu", rules)))
    with open(os.path.join(out, "amdgpu.fpu"), "w") as f:
        f.write("\n".join(fpu_units(tree)) + "\n")
    for name, (units, excluded) in lists:
        with open(os.path.join(out, name + ".txt"), "w") as f:
            f.write("\n".join(units) + "\n")
        if excluded:
            with open(os.path.join(out, name + ".excluded"), "w") as f:
                f.write("".join("%s\t%s\n" % pair for pair in excluded))
        print("%s: %d units, %d excluded" % (name, len(units), len(excluded)))


if __name__ == "__main__":
    main()
