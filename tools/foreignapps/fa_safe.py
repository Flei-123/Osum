# SPDX-License-Identifier: GPL-2.0-only
"""Safe extraction of untrusted archive members into a staging root."""
import os
import tarfile


class UnsafeArchive(Exception):
    pass


def clean_name(name):
    parts = [p for p in name.split("/") if p not in ("", ".")]
    if any(p == ".." for p in parts):
        raise UnsafeArchive("path escapes the package root: %s" % name)
    return "/".join(parts)


def extract_tar(tar, dest, skip_prefixes=()):
    """Write regular files, dirs and symlinks; refuse devices and fifos."""
    written = []
    for member in tar.getmembers():
        rel = clean_name(member.name)
        if not rel or rel.startswith(skip_prefixes):
            continue
        target = os.path.join(dest, rel)
        if member.isdir():
            os.makedirs(target, exist_ok=True)
        elif member.isreg():
            os.makedirs(os.path.dirname(target), exist_ok=True)
            with open(target, "wb") as out:
                out.write(tar.extractfile(member).read())
            os.chmod(target, member.mode & 0o755 | 0o644)
            written.append(rel)
        elif member.issym():
            os.makedirs(os.path.dirname(target), exist_ok=True)
            if os.path.lexists(target):
                os.unlink(target)
            os.symlink(member.linkname, target)
            written.append(rel)
        elif member.islnk():
            continue  # hard links are rare in debs and not needed for Etappe 1
        else:
            raise UnsafeArchive("device or special file in archive: %s" % member.name)
    return written


def tree_files(root):
    out = []
    for base, _dirs, files in os.walk(root):
        for name in files:
            out.append(os.path.relpath(os.path.join(base, name), root))
    return sorted(out)
