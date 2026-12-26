#!/usr/bin/env python3
"""Turn the Mesa build into a package tree: root/, files.tsv, needed.txt and a deterministic tar.

usage: collect.py <build root> <stage> <mesa source> <package dir>
"""
import glob
import hashlib
import json
import os
import shutil
import subprocess
import sys
import tarfile

RUNTIME_PATTERNS = (
    "usr/bin/t_gputri",
    "usr/lib/libEGL.so.*",
    "usr/lib/libGLESv2.so.*",
    "usr/lib/libgbm.so.*",
    "usr/lib/libgallium-*.so",
    "usr/lib/libvulkan_intel.so",
    "usr/lib/gbm/*",
    "usr/lib/dri/*",
    "usr/share/drirc.d/*",
)
# Sonames the base runtime `linuxrt` already installs; every other NEEDED library ships in this package.
LINUXRT_PROVIDES = (
    "libc.musl-x86_64.so.1", "libexpat.so.1", "libgcc_s.so.1", "libstdc++.so.6", "libwayland-client.so.0",
    "libz.so.1", "libzstd.so.1",
)
LINUXRT_PREFIXES = ("libxcb",)
# The Khronos loader is opened by name (apps, zink), so no NEEDED line pulls it in.
DLOPENED = ("libvulkan.so.1",)
LIBRARY_DIRS = ("usr/lib", "lib")
# Its own file name: Debian's anv ICD of the glibc runtime is called intel_icd.x86_64.json and lives in the same folder.
ICD_SOURCE = "usr/share/vulkan/icd.d/intel_icd.x86_64.json"
ICD_TARGET = "usr/share/vulkan/icd.d/intel_musl_icd.x86_64.json"
LICENSE_DIR = "usr/share/licenses/mesa"
LICENSE_FILES = ("licenses/MIT", "licenses/SGI-B-2.0", "licenses/BSL-1.0", "licenses/Apache-2.0", "docs/license.rst")
THIRD_PARTY = "libdrm (MIT) and Vulkan-Loader (Apache-2.0), unmodified Alpine 3.24 binaries; see apk-installed.txt.\n"


def sha256_file(path):
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        for block in iter(lambda: handle.read(1 << 20), b""):
            digest.update(block)
    return digest.hexdigest()


def copy_entry(source, root, rel):
    target = os.path.join(root, rel)
    os.makedirs(os.path.dirname(target), exist_ok=True)
    if os.path.islink(source):
        os.symlink(os.readlink(source), target)
    else:
        shutil.copy2(source, target)
    return rel


def copy_runtime(stage, root):
    copied = []
    for pattern in RUNTIME_PATTERNS:
        for path in sorted(glob.glob(os.path.join(stage, pattern))):
            copied.append(copy_entry(path, root, os.path.relpath(path, stage)))
    return copied


def needed_of(path):
    out = subprocess.run(["readelf", "-d", path], check=True, capture_output=True, text=True).stdout
    return [line.split("[", 1)[1].split("]", 1)[0] for line in out.splitlines() if "(NEEDED)" in line]


def is_elf(path):
    with open(path, "rb") as handle:
        return handle.read(4) == b"\x7fELF"


def copy_library(build_root, root, soname):
    """Copy the soname (and the file it links to) from the build root."""
    for directory in LIBRARY_DIRS:
        path = os.path.join(build_root, directory, soname)
        if not os.path.lexists(path):
            continue
        rels = [copy_entry(path, root, "usr/lib/" + soname)]
        if os.path.islink(path):
            target = os.path.basename(os.readlink(path))
            rels.append(copy_entry(os.path.join(build_root, directory, target), root, "usr/lib/" + target))
        return rels
    raise SystemExit("collect: %s is needed but not in the build root" % soname)


def provided_by_linuxrt(soname):
    return soname in LINUXRT_PROVIDES or soname.startswith(LINUXRT_PREFIXES)


def copy_dependencies(build_root, root, rels):
    """Add every library the packaged ELF files need that linuxrt does not have; returns all NEEDED sonames."""
    needed, added = set(), []
    for soname in DLOPENED:
        added += copy_library(build_root, root, soname)
    queue = rels + added
    shipped = {os.path.basename(rel) for rel in rels + added}
    while queue:
        path = os.path.join(root, queue.pop())
        if os.path.islink(path) or not is_elf(path):
            continue
        for soname in needed_of(path):
            needed.add(soname)
            if soname not in shipped and not provided_by_linuxrt(soname):
                new = copy_library(build_root, root, soname)
                added += new
                queue += new
                shipped.update(os.path.basename(rel) for rel in new)
    return sorted(set(added)), needed


def copy_icd(stage, root):
    with open(os.path.join(stage, ICD_SOURCE), encoding="utf-8") as handle:
        manifest = json.load(handle)
    manifest["ICD"]["library_path"] = "/usr/lib/libvulkan_intel.so"
    target = os.path.join(root, ICD_TARGET)
    os.makedirs(os.path.dirname(target), exist_ok=True)
    with open(target, "w", encoding="utf-8") as handle:
        json.dump(manifest, handle, indent=4)
    return ICD_TARGET


def copy_licenses(source, root):
    target = os.path.join(root, LICENSE_DIR)
    os.makedirs(target, exist_ok=True)
    for name in LICENSE_FILES:
        shutil.copy2(os.path.join(source, name), os.path.join(target, os.path.basename(name)))
    with open(os.path.join(target, "THIRD-PARTY"), "w", encoding="utf-8") as handle:
        handle.write(THIRD_PARTY)
    return sorted(os.path.join(LICENSE_DIR, n) for n in os.listdir(target))


def manifest_line(root, rel):
    path = os.path.join(root, rel)
    if os.path.islink(path):
        return "l\t/%s\t%s\n" % (rel, os.readlink(path))
    return "f\t/%s\t%d\t%s\n" % (rel, os.path.getsize(path), sha256_file(path))


def write_tar(root, rels, tar_path):
    with tarfile.open(tar_path, "w", format=tarfile.GNU_FORMAT) as archive:
        for rel in sorted(rels):
            info = archive.gettarinfo(os.path.join(root, rel), arcname=rel)
            info.uid = info.gid = 0
            info.uname = info.gname = ""
            info.mtime = 0
            info.mode = 0o755 if info.isreg() and rel.endswith(".so") or ".so." in rel else info.mode & 0o755
            if info.isreg():
                with open(os.path.join(root, rel), "rb") as handle:
                    archive.addfile(info, handle)
            else:
                archive.addfile(info)


def main():
    build_root, stage, source, out = sys.argv[1:5]
    root = os.path.join(out, "root")
    rels = copy_runtime(stage, root)
    for required in ("usr/lib/libgallium-", "usr/lib/libvulkan_intel.so", "usr/bin/t_gputri"):
        if not any(r.startswith(required) for r in rels):
            raise SystemExit("collect: %s missing in the stage tree" % required)
    libraries, needed = copy_dependencies(build_root, root, rels)
    rels = sorted(set(rels + libraries + [copy_icd(stage, root)] + copy_licenses(source, root)))
    with open(os.path.join(out, "files.tsv"), "w", encoding="utf-8") as handle:
        handle.writelines(manifest_line(root, rel) for rel in rels)
    with open(os.path.join(out, "needed.txt"), "w", encoding="utf-8") as handle:
        handle.writelines("%s\n" % soname for soname in sorted(needed))
    tar_path = os.path.join(out, os.path.basename(out) + ".tar")
    write_tar(root, rels, tar_path)
    with open(tar_path + ".sha256", "w", encoding="utf-8") as handle:
        handle.write("%s  %s\n" % (sha256_file(tar_path), os.path.basename(tar_path)))


if __name__ == "__main__":
    main()
