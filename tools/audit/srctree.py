import os
import re
import subprocess

IMPORT_RE = re.compile(r"^import ([a-z0-9_.]+)", re.M)
KERNEL_ROOTS = ("kernel/kmain.fi", "kernel/uprog.fi")
BIG_FILE_LINES = 400


def tracked_sources(root, suffix=".fi"):
    out = subprocess.run(["git", "-C", root, "ls-files", "-z"],
                         capture_output=True, check=True).stdout
    names = [n.decode() for n in out.split(b"\0") if n]
    return sorted(n for n in names if n.endswith(suffix))


def read_text(root, rel):
    with open(os.path.join(root, rel), "rb") as handle:
        return handle.read().decode("utf-8", "replace")


def line_count(root, rel):
    with open(os.path.join(root, rel), "rb") as handle:
        return handle.read().count(b"\n")


def resolve_import(root, name):
    # Kernel builds see kernel/ first and lib/ as FIRNLIB (tools/build-kernel.sh).
    rel = name.replace(".", "/") + ".fi"
    for base in ("kernel", "lib"):
        path = f"{base}/{rel}"
        if os.path.isfile(os.path.join(root, path)):
            return path
    return None


def import_closure(root, roots=KERNEL_ROOTS):
    seen = set()
    todo = [r for r in roots if os.path.isfile(os.path.join(root, r))]
    while todo:
        rel = todo.pop()
        if rel in seen:
            continue
        seen.add(rel)
        for name in IMPORT_RE.findall(read_text(root, rel)):
            target = resolve_import(root, name)
            if target and target not in seen:
                todo.append(target)
    return sorted(seen)


def subsystem(rel):
    parts = rel.split("/")
    if len(parts) <= 2:
        return parts[0] + "/(top)"
    return "/".join(parts[:2])


def source_dirs(files):
    return sorted({os.path.dirname(f) for f in files})
