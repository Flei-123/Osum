#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Static integrity and collision checker for Settings widget IDs."""

import glob
import os
import re
import sys

REGISTRY_REL = "kernel/user/settings/setids.fi"
CONST_RE = re.compile(r"^\s*const\s+(K_[A-Za-z0-9_]+)\s*:\s*u64\s*=\s*(\d+)\s*$")
SPAN_SUFFIX = "_SPAN"
BOUND_NAMES = {"K_COUNT"}
CHOICE_KEY_RE = re.compile(r"\bsetids\.(K_[A-Za-z0-9_]+)\b")
KVAL_IDX_RE = re.compile(r"setbase\.kval\[\(\s*setids\.(K_[A-Za-z0-9_]+)\s*\)\s+as\s+usize\]")
KVAL_DECL_RE = re.compile(r"static\s+mut\s+kval\s*:\s*\[u64;\s*(\d+)\]")
ARITH_RE = re.compile(r"\bsetids\.(K_[A-Za-z0-9_]+)\s*\+")


def settings_sources(root):
    files = set()
    for pat in ("kernel/user/settings.fi", "kernel/user/set*.fi", "kernel/user/settings/*.fi"):
        for path in glob.glob(os.path.join(root, pat)):
            rel = os.path.relpath(path, root)
            if rel == "kernel/user/settingsd.fi":
                continue
            files.add(rel)
    return sorted(files)


def parse_registry(root, errors):
    reg_path = os.path.join(root, REGISTRY_REL)
    if not os.path.isfile(reg_path):
        errors.append("missing central registry: %s" % REGISTRY_REL)
        return {}, {}, {}
    ids = {}
    spans = {}
    bounds = {}
    with open(reg_path, encoding="utf-8", errors="replace") as fh:
        for lineno, line in enumerate(fh, 1):
            m = CONST_RE.match(line)
            if not m:
                continue
            name, val = m.group(1), int(m.group(2))
            if name in BOUND_NAMES:
                bounds[name] = (val, lineno)
            elif name.endswith(SPAN_SUFFIX):
                base = name[:-len(SPAN_SUFFIX)]
                if base in spans:
                    errors.append("%s:%d duplicate span %s" % (REGISTRY_REL, lineno, name))
                spans[base] = (val, lineno)
            else:
                if name in ids:
                    errors.append("%s:%d duplicate constant name %s" % (REGISTRY_REL, lineno, name))
                ids[name] = (val, lineno)
    for base, (span, lineno) in sorted(spans.items()):
        if base not in ids:
            errors.append("%s:%d orphan span %s_SPAN without %s" % (REGISTRY_REL, lineno, base, base))
        if span < 1:
            errors.append("%s:%d invalid span %d for %s" % (REGISTRY_REL, lineno, span, base))
    return ids, spans, bounds


def check_stray_defs(root, files, errors):
    for rel in files:
        if rel == REGISTRY_REL:
            continue
        path = os.path.join(root, rel)
        with open(path, encoding="utf-8", errors="replace") as fh:
            for lineno, line in enumerate(fh, 1):
                m = CONST_RE.match(line)
                if m:
                    errors.append(
                        "%s:%d stray widget ID %s=%s (must live in %s)"
                        % (rel, lineno, m.group(1), m.group(2), REGISTRY_REL)
                    )


def check_collisions(ids, spans, errors):
    occupied = {}
    for name, (val, lineno) in sorted(ids.items(), key=lambda kv: (kv[1][0], kv[0])):
        span = spans[name][0] if name in spans else 1
        for slot in range(val, val + span):
            if slot in occupied:
                other_name, other_line = occupied[slot]
                errors.append(
                    "collision on ID %d: %s (%s:%d) overlaps %s (%s:%d)"
                    % (slot, name, REGISTRY_REL, lineno, other_name, REGISTRY_REL, other_line)
                )
            else:
                occupied[slot] = (name, lineno)


def extract_fn_body(text, fn_name):
    marker = "fn %s(" % fn_name
    start = text.find(marker)
    if start < 0:
        return ""
    end = text.find("\nfn ", start + 1)
    return text[start:] if end < 0 else text[start:end]


def check_references_and_bounds(root, files, ids, spans, bounds, errors):
    k_count = bounds.get("K_COUNT", (0, 0))[0]
    if k_count <= 0:
        errors.append("%s missing K_COUNT bound" % REGISTRY_REL)

    setbase_path = os.path.join(root, "kernel/user/settings/setbase.fi")
    if os.path.isfile(setbase_path):
        sb = open(setbase_path, encoding="utf-8", errors="replace").read()
        m = KVAL_DECL_RE.search(sb)
        if not m:
            errors.append("kernel/user/settings/setbase.fi missing kval array declaration")
        elif int(m.group(1)) != k_count:
            errors.append(
                "setbase.kval size %d does not match setids.K_COUNT %d"
                % (int(m.group(1)), k_count)
            )

    known = set(ids.keys()) | set(bounds.keys()) | {b + SPAN_SUFFIX for b in spans}
    for rel in files:
        text = open(os.path.join(root, rel), encoding="utf-8", errors="replace").read()
        for m in CHOICE_KEY_RE.finditer(text):
            name = m.group(1)
            if name not in known:
                errors.append("%s references undefined setids.%s" % (rel, name))
        for m in KVAL_IDX_RE.finditer(text):
            name = m.group(1)
            if name in ids and ids[name][0] >= k_count:
                errors.append(
                    "%s indexes kval[%s=%d] >= K_COUNT (%d)"
                    % (rel, name, ids[name][0], k_count)
                )
        for m in ARITH_RE.finditer(text):
            name = m.group(1)
            if name in ids and name not in spans:
                errors.append(
                    "%s computes %s + offset, but %s_SPAN is not declared in %s"
                    % (rel, name, name, REGISTRY_REL)
                )

    ent_path = os.path.join(root, "kernel/user/settings/setacctent.fi")
    if os.path.isfile(ent_path):
        body = extract_fn_body(open(ent_path, encoding="utf-8", errors="replace").read(), "is_choice")
        for m in CHOICE_KEY_RE.finditer(body):
            name = m.group(1)
            if name in ids and ids[name][0] >= k_count:
                errors.append(
                    "setacctent.is_choice(%s=%d) >= K_COUNT (%d) would overflow kval[]"
                    % (name, ids[name][0], k_count)
                )


def main():
    root = sys.argv[1] if len(sys.argv) > 1 else "."
    errors = []
    files = settings_sources(root)
    ids, spans, bounds = parse_registry(root, errors)
    check_stray_defs(root, files, errors)
    check_collisions(ids, spans, errors)
    check_references_and_bounds(root, files, ids, spans, bounds, errors)
    for err in errors:
        print("FAIL: %s" % err)
    if errors:
        print("SETIDS: %d errors" % len(errors))
        return 1
    print("SETIDS: ok (%d IDs, %d ranges, 0 collisions)" % (len(ids), len(spans)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
