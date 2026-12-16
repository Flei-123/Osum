#!/usr/bin/env python3
import contextlib
import io
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
BASELINE = os.path.join(ROOT, "tools", "radius", "baseline.tsv")
CALL = re.compile(rb"\bcv_(?:round|ring)(?:_a|_rgb|_raw)?\(")
FIXED_RADIUS = re.compile(rb"^(?:[A-Z][A-Z0-9_]*|\d+)(?: \* s)?$|^fuiscene\.sp\(\d+\)$")
RADIUS_ARG = 4
DEFINITIONS = {"kernel/user/fuiscene.fi", "kernel/user/fuiscene/fscore.fi"}


def call_args(text, start):
    depth = 1
    args = []
    cur = start
    for i in range(start, len(text)):
        c = text[i : i + 1]
        if c == b"(":
            depth += 1
        elif c == b")":
            depth -= 1
            if depth == 0:
                args.append(text[cur:i].strip())
                return args
        elif c == b"," and depth == 1:
            args.append(text[cur:i].strip())
            cur = i + 1
    return args


def fixed_radius_calls(text):
    total = 0
    for m in CALL.finditer(text):
        if text[max(0, m.start() - 3) : m.start()] == b"fn ":
            continue
        args = call_args(text, m.end())
        if len(args) > RADIUS_ARG and FIXED_RADIUS.match(args[RADIUS_ARG]):
            total += 1
    return total


def tracked_sources(root):
    out = subprocess.run(["git", "ls-files", "kernel", "lib"], cwd=root, capture_output=True, check=True).stdout
    for line in out.decode().splitlines():
        if line.endswith(".fi") and line not in DEFINITIONS:
            yield line


def count(root):
    counts = {}
    for rel in tracked_sources(root):
        path = os.path.join(root, rel)
        if os.path.exists(path):
            n = fixed_radius_calls(open(path, "rb").read())
            if n:
                counts[rel] = n
    return counts


def read_baseline(path):
    base = {}
    for line in open(path, encoding="utf-8"):
        line = line.rstrip("\n")
        if line and not line.startswith("#"):
            rel, n = line.split("\t")
            base[rel] = int(n)
    return base


def write_baseline(path, counts):
    with open(path, "w", encoding="utf-8") as f:
        f.write("# file\tfixed-radius cv_round/cv_ring calls (may only shrink)\n")
        for rel in sorted(counts):
            f.write("%s\t%d\n" % (rel, counts[rel]))


def compare(counts, base):
    bad = 0
    for rel, n in sorted(counts.items()):
        allowed = base.get(rel, 0)
        if n > allowed:
            print("RATCHET %s: %d fixed radii, allowed %d (use tokens.radius)" % (rel, n, allowed))
            bad += 1
        elif n < allowed:
            print("SHRUNK  %s: %d < baseline %d (run update)" % (rel, n, allowed))
            bad += 1
    for rel in sorted(set(base) - set(counts)):
        print("SHRUNK  %s: 0 < baseline %d (run update)" % (rel, base[rel]))
        bad += 1
    return bad


def selftest(counts):
    probe = dict(counts)
    probe[sorted(counts)[0]] += 1
    fresh = dict(counts)
    fresh["kernel/user/zz_new_file.fi"] = 1
    base = read_baseline(BASELINE)
    parsed = fixed_radius_calls(b"fn f() {\n    fuiscene.cv_round(x, y, w, h,\n        8 * s, role)\n    fuiscene.cv_ring(x, y, w, h, tokens.radius(tokens.R_MEDIUM, s), role)\n}\n")
    with contextlib.redirect_stdout(io.StringIO()):
        grown = compare(probe, base)
        added = compare(fresh, base)
    ok = grown > 0 and added > 0 and parsed == 1
    print("radius ratchet selftest: %s" % ("OK" if ok else "FAIL"))
    return ok


def update(counts):
    if os.path.exists(BASELINE):
        old = read_baseline(BASELINE)
        for rel, n in counts.items():
            if n > old.get(rel, 0):
                sys.exit("refusing to grow baseline: %s" % rel)
    write_baseline(BASELINE, counts)
    print("baseline: %d files, %d fixed radii" % (len(counts), sum(counts.values())))


def main():
    mode = sys.argv[1] if len(sys.argv) > 1 else "check"
    counts = count(ROOT)
    if mode == "update":
        update(counts)
        return
    if mode == "selftest":
        sys.exit(0 if selftest(counts) else 1)
    bad = compare(counts, read_baseline(BASELINE))
    print("radius ratchet: %s (%d fixed radii in %d files)" % ("FAIL" if bad else "OK", sum(counts.values()), len(counts)))
    sys.exit(1 if bad else 0)


main()
