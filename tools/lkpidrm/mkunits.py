#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Derive the pinned unit lists of the DRM ladders from a fetched `drmtree` (usage: mkunits.py <tree> <out-dir>)."""
import os
import re
import sys

DRM = "drivers/gpu/drm"
# Linux files that duplicate the kernel's own DRM core (docs/GPU-PLAN.md 3.2): the shim provides their API instead.
CORE_DUPLICATES = {"file", "ioctl", "gem", "prime", "syncobj", "drv", "vblank", "mode_config", "mode_object", "auth", "lease"}
# Not part of the helper layer: sysfs/debugfs/console glue, legacy UAPI, userspace-ABI compat.
SKIPPED_HELPERS = re.compile(r"drm_(sysfs|debugfs|debugfs_crc|ioc32|pci|agpsupport|trace_points|draw)\.c$|drm_(client|fb|fbdev|panic|legacy)")
I915_SKIP = re.compile(r"/(selftests|gvt)/|/(selftest_|mock_)[^/]*$")
# AMD ASIC generations the Renoir/Barcelo part (GC 9.3, SDMA 4.1, PSP 12, SMU 12, DCN 2.1) never uses.
AMD_OTHER_ASIC = re.compile(
    r"/dcn(3|4)|dcn_?(3|4)|/dml2/|dce(60|80|100|112|120)|/(si|cik|vi|nv|soc21|soc24)\.c$|sienna|navi|aldebaran|arcturus|"
    r"_v(3|5|6|7|8|10|11|12|13|14)_\d|gfx_v9_4|mes_|imu_|umsch|lsdma|sdma_v[0-35-7]|(vce|uvd)_v|dce_v|nbio_v(2|4|6)|smu_v1[1-9]|smu_v13|smu_v14|"
    r"/(si|cik|vi|nv)_|/amdkfd/|/acp/|/amdxcp/")
AMD_DIRS = ("amd/amdgpu", "amd/pm", "amd/display")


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
           if os.path.basename(u)[4:-2] not in CORE_DUPLICATES and not SKIPPED_HELPERS.search(u) and os.path.basename(u).startswith("drm_")]
    fences = ["drivers/dma-buf/" + n for n in ("dma-fence.c", "dma-fence-array.c", "dma-fence-chain.c", "dma-fence-unwrap.c", "dma-resv.c", "sync_file.c")]
    libs = ["lib/" + n for n in ("xarray.c", "idr.c", "rbtree.c", "list_sort.c")]
    return fences + libs + top + sources(tree, DRM + "/scheduler", False) + sources(tree, DRM + "/ttm", False) + \
        sources(tree, DRM + "/display", False) + ["drivers/video/hdmi.c"]


def i915(tree):
    return [u for u in sources(tree, DRM + "/i915", True) if not I915_SKIP.search(u)]


def amdgpu(tree):
    units = []
    for d in AMD_DIRS:
        units += sources(tree, DRM + "/" + d, True)
    return [u for u in units if not AMD_OTHER_ASIC.search(u)]


def main():
    tree, out = sys.argv[1], sys.argv[2]
    for name, fn in (("drmcore", drmcore), ("i915", i915), ("amdgpu", amdgpu)):
        units = fn(tree)
        with open(os.path.join(out, name + ".txt"), "w") as f:
            f.write("\n".join(units) + "\n")
        print("%s: %d units" % (name, len(units)))


if __name__ == "__main__":
    main()
