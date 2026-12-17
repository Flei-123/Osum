# SPDX-License-Identifier: GPL-2.0-only
"""Debian `Packages` index: parsing and dependency closure for the glibc runtime."""
import re

DEP_ITEM = re.compile(r"^\s*([a-z0-9][a-z0-9+.\-]*)(?::[a-z0-9]+)?")


def parse_index(text):
    """Return {package name: fields} for the stanzas of a Packages file."""
    packages = {}
    for stanza in text.split("\n\n"):
        fields = {}
        key = None
        for line in stanza.splitlines():
            if line[:1] in (" ", "\t") and key:
                fields[key] += "\n" + line
            elif ":" in line:
                key, _, value = line.partition(":")
                fields[key] = value.strip()
        if "Package" in fields:
            packages[fields["Package"]] = fields
    return packages


def provides_map(packages):
    """Virtual package name -> real package names (only the first provider is used on a tie)."""
    virtual = {}
    for name, fields in packages.items():
        for item in fields.get("Provides", "").split(","):
            match = DEP_ITEM.match(item)
            if match:
                virtual.setdefault(match.group(1), []).append(name)
    return virtual


def dependency_groups(fields):
    """Depends + Pre-Depends as a list of alternative-name lists."""
    groups = []
    for key in ("Pre-Depends", "Depends"):
        for group in fields.get(key, "").split(","):
            names = [m.group(1) for m in (DEP_ITEM.match(a) for a in group.split("|")) if m]
            if names:
                groups.append(names)
    return groups


def closure(packages, seeds, excluded):
    """Names reachable from `seeds`; the first available alternative of each group wins.

    Raises KeyError for a seed or a dependency group that no package can satisfy, so a
    changed index cannot silently shrink the runtime."""
    virtual = provides_map(packages)
    chosen, queue = [], list(seeds)
    while queue:
        name = queue.pop(0)
        if name in chosen or name in excluded:
            continue
        if name not in packages:
            raise KeyError("package not in index: " + name)
        chosen.append(name)
        for group in dependency_groups(packages[name]):
            queue.append(_pick(group, packages, virtual, excluded, chosen))
    return sorted(chosen)


def _pick(group, packages, virtual, excluded, chosen):
    for alt in group:
        if alt in excluded or alt in chosen:
            return alt
    for alt in group:
        if alt in packages:
            return alt
        if virtual.get(alt):
            return virtual[alt][0]
    raise KeyError("unsatisfiable dependency group: " + " | ".join(group))
