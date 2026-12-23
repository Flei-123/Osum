# SPDX-License-Identifier: GPL-2.0-only
"""The package list (seeds.tsv) and which Debian packages each Store package ships."""
import collections
import lzma
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
RUNTIME_DIR = os.path.normpath(os.path.join(HERE, "..", "foreignapps", "runtime"))
sys.path.insert(0, RUNTIME_DIR)
import debindex
import fetch

RUNTIME = "runtime-glibc-debian13"
SEEDS = os.path.join(HERE, "seeds.tsv")
LOCK = os.path.join(HERE, "devpkgs.lock")
META = "dev-all"

Package = collections.namedtuple("Package", "name title summary seeds")
Pinned = collections.namedtuple("Pinned", "package deb version filename sha256")


def read_registry(path=SEEDS):
    packages, excluded = [], set()
    for line in open(path, encoding="utf-8"):
        if not line.strip() or line.startswith("#"):
            continue
        fields = line.rstrip("\n").split("\t")
        if fields[0] == "package":
            packages.append(Package(fields[1], fields[2], fields[3], []))
        elif fields[0] == "seed":
            packages[-1].seeds.append(fields[1])
        elif fields[0] == "exclude":
            excluded.add(fields[1])
        else:
            raise ValueError("%s: unknown row %r" % (path, line))
    return packages, excluded


def store_package_names(path=SEEDS):
    """Every package this folder publishes to the Store, the collection included."""
    return {p.name for p in read_registry(path)[0]} | {META}


def runtime_members():
    """Debian packages the glibc runtime already ships; no dev package repeats them."""
    lock = os.path.join(RUNTIME_DIR, RUNTIME + ".lock")
    return {l.split("\t")[0] for l in open(lock, encoding="utf-8") if l.strip() and not l.startswith("#")}


def split_closures(index, packages, excluded, shipped):
    """{store package: [debian names]}: each Debian package lands in the first package that needs it."""
    owned, seen = {}, set(shipped)
    for package in packages:
        members = debindex.closure(index, package.seeds, excluded)
        owned[package.name] = [n for n in members if n not in seen]
        seen.update(owned[package.name])
    return owned


def load_index(cache):
    os.makedirs(cache, exist_ok=True)
    path = os.path.join(cache, "Packages.xz")
    if not os.path.exists(path):
        fetch.download(fetch.INDEX_URL, path)
    with lzma.open(path, "rt", encoding="utf-8") as handle:
        return debindex.parse_index(handle.read())


def write_lock(cache):
    packages, excluded = read_registry()
    index = load_index(cache)
    owned = split_closures(index, packages, excluded, runtime_members())
    lines = ["# Pinned Debian %s packages: store package, name, version, pool file, sha256, installed KiB." % fetch.SUITE]
    for store, names in owned.items():
        size = 0
        for name in names:
            f = index[name]
            size += int(f.get("Installed-Size", "0"))
            lines.append("\t".join((store, name, f["Version"], f["Filename"], f["SHA256"], f.get("Installed-Size", "0"))))
        print("%-11s %4d debs %7d KiB installed" % (store, len(names), size))
    with open(LOCK, "w", encoding="utf-8") as handle:
        handle.write("\n".join(lines) + "\n")


def read_lock(path=LOCK):
    rows = [l.rstrip("\n").split("\t") for l in open(path, encoding="utf-8") if l.strip() and not l.startswith("#")]
    if not rows:
        raise SystemExit("devpkgs: empty lock file " + path)
    return [Pinned(*r[:5]) for r in rows]
