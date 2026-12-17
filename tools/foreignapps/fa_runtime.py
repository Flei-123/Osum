# SPDX-License-Identifier: GPL-2.0-only
"""Shared runtime packages: which Debian packages each one provides."""
import os

HERE = os.path.dirname(os.path.abspath(__file__))
REGISTRY = os.path.join(HERE, "runtimes.tsv")
APPIMAGE_RUNTIME = "runtime-glibc-debian13"  # AppImages bundle libs but need the host libc


def load(path=REGISTRY):
    runtimes = {}
    with open(path, encoding="utf-8") as handle:
        for line in handle:
            if line.strip() and not line.startswith("#"):
                name, libc, state, provides = (line.rstrip("\n").split("\t") + [""] * 4)[:4]
                runtimes[name] = {"libc": libc, "state": state, "provides": set(filter(None, provides.split(",")))}
    return runtimes


def resolve(groups, runtimes):
    """Map each Depends group to a runtime. Returns (needed runtimes, unmet group texts)."""
    needed, unmet = set(), []
    for group in groups:
        hit = next((r for r, info in runtimes.items() for name, _v in group if name in info["provides"]), None)
        if hit:
            needed.add(hit)
        else:
            unmet.append(" | ".join(name + (" (%s)" % v if v else "") for name, v in group))
    return sorted(needed), unmet
