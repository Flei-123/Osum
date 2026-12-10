#!/usr/bin/env python3
import glob
import hashlib
import os
import shutil
import subprocess
import sys
import tarfile

RUNTIME_PATTERNS = (
    "usr/lib/libEGL.so.*",
    "usr/lib/libGLESv2.so.*",
    "usr/lib/libgbm.so.*",
    "usr/lib/libgallium-*.so",
    "usr/lib/gbm/*",
    "usr/lib/dri/*",
    "usr/share/drirc.d/*",
)
LICENSE_DIR = "usr/share/licenses/mesa-virgl"
LICENSE_FILES = ("licenses/MIT", "licenses/SGI-B-2.0", "licenses/BSL-1.0", "docs/license.rst")


def sha256_file(path):
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        for block in iter(lambda: handle.read(1 << 20), b""):
            digest.update(block)
    return digest.hexdigest()


def copy_runtime(stage, root):
    copied = []
    for pattern in RUNTIME_PATTERNS:
        for path in sorted(glob.glob(os.path.join(stage, pattern))):
            rel = os.path.relpath(path, stage)
            target = os.path.join(root, rel)
            os.makedirs(os.path.dirname(target), exist_ok=True)
            if os.path.islink(path):
                os.symlink(os.readlink(path), target)
            else:
                shutil.copy2(path, target)
            copied.append(rel)
    return copied


def copy_licenses(source, root):
    target = os.path.join(root, LICENSE_DIR)
    os.makedirs(target, exist_ok=True)
    for name in LICENSE_FILES:
        shutil.copy2(os.path.join(source, name), os.path.join(target, os.path.basename(name)))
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


def needed_libraries(root, rels):
    lines = []
    for rel in rels:
        path = os.path.join(root, rel)
        if os.path.islink(path) or ".so" not in rel:
            continue
        dump = subprocess.run(["readelf", "-d", path], capture_output=True, text=True).stdout
        names = sorted(l.split("[")[1].rstrip("]") for l in dump.splitlines() if "(NEEDED)" in l)
        lines.append("%s: %s\n" % (rel, " ".join(names)))
    return "".join(lines)


def main():
    stage, source, out = sys.argv[1:4]
    root = os.path.join(out, "root")
    rels = copy_runtime(stage, root) + copy_licenses(source, root)
    if not any(r.startswith("usr/lib/libgallium-") for r in rels):
        raise SystemExit("collect: libgallium missing in the stage tree")
    with open(os.path.join(out, "files.tsv"), "w", encoding="utf-8") as handle:
        handle.writelines(manifest_line(root, rel) for rel in rels)
    with open(os.path.join(out, "needed.txt"), "w", encoding="utf-8") as handle:
        handle.write(needed_libraries(root, rels))
    tar_path = os.path.join(out, os.path.basename(out) + ".tar")
    write_tar(root, rels, tar_path)
    with open(tar_path + ".sha256", "w", encoding="utf-8") as handle:
        handle.write("%s  %s\n" % (sha256_file(tar_path), os.path.basename(tar_path)))


if __name__ == "__main__":
    main()
