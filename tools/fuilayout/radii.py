#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
BASELINE = os.path.join(ROOT, "tools", "fuilayout", "radii_baseline.tsv")
RADIUS_ARG = {"cv_round_rgb": 4, "cv_round_raw": 4, "cv_round_a": 4, "cv_round": 4, "cv_ring_a": 4, "cv_ring_raw": 4,
              "cv_ring_rgb": 4, "cv_ring": 4, "round_rect": 5, "round_ring": 5, "rrect": 4}
CALL = re.compile(r"\b(?:[a-z_0-9]+\.)?(%s)\(" % "|".join(sorted(RADIUS_ARG, key=len, reverse=True)))
TOKEN_MARKERS = ("rb(", "rf(", "rp(", "rb_px(", "rpill(", "rless(", "win_round(", "radius(", "theme_shape", "r_button", "r_window",
                 "r_panel", "r_field", "type_radius", "role_radius", "card_rp(", "elev_radius(", "radius_px(", "radius_eff(", "rtok(", "rtokf(", "rpill_px(", "radius_scaled(")
SKIP_FILES = ("kernel/user/uikit/uiradius.fi",)


def split_args(text, start):
    depth, cur, out = 1, "", []
    for ch in text[start:]:
        if ch in "([":
            depth += 1
        elif ch in ")]":
            depth -= 1
            if depth == 0:
                break
        if ch == "," and depth == 1:
            out.append(cur.strip())
            cur = ""
        else:
            cur += ch
    out.append(cur.strip())
    return out


def classify(expr):
    expr = re.sub(r"\bas (?:u64|f64|u32|usize|i64)\b", "", expr).strip()
    if any(m in expr for m in TOKEN_MARKERS):
        return "token"
    if re.fullmatch(r"0(\.0)?( as (u64|f64))?", expr):
        return "square"
    if re.search(r"[1-9]", expr) and not re.fullmatch(r"[a-z_0-9. ]+ / 2(\.0)?", expr):
        return "hard"
    return "derived"


def scan_file(root, rel):
    text = open(os.path.join(root, rel), encoding="utf-8", errors="replace").read()
    counts = {"token": 0, "square": 0, "hard": 0, "derived": 0}
    sites = []
    for m in CALL.finditer(text):
        if re.search(r"fn\s+$", text[max(0, m.start() - 4):m.start()]):
            continue
        args = split_args(text, m.end())
        idx = RADIUS_ARG[m.group(1)]
        if len(args) <= idx:
            continue
        kind = classify(args[idx])
        counts[kind] += 1
        if kind == "hard":
            sites.append((text.count("\n", 0, m.start()) + 1, m.group(1), args[idx]))
    return counts, sites


def scan(root):
    files = subprocess.run(["git", "ls-files", "kernel/user"], cwd=root, capture_output=True, text=True, check=True).stdout.split()
    result = {}
    for rel in files:
        if rel.endswith(".fi") and rel not in SKIP_FILES and os.path.exists(os.path.join(root, rel)):
            counts, sites = scan_file(root, rel)
            if sum(counts.values()):
                result[rel] = (counts, sites)
    return result


def read_baseline():
    base = {}
    if os.path.exists(BASELINE):
        for line in open(BASELINE, encoding="utf-8"):
            if line.strip() and not line.startswith("#"):
                rel, n = line.rstrip("\n").split("\t")
                base[rel] = int(n)
    return base


def selftest():
    cases = {"8": "hard", "fuiscene.sp(6)": "hard", "r + 2.0": "hard", "fuiscene.rtok(8)": "token",
             "fscore.rtokf(1.5)": "token", "fuiscene.rpill_px(d + 4)": "token", "0": "square", "r": "derived"}
    bad = [(e, classify(e), want) for e, want in cases.items() if classify(e) != want]
    for expr, got, want in bad:
        print("SELFTEST radii: %s -> %s, want %s" % (expr, got, want))
    return 1 if bad else 0


def main():
    args = sys.argv[1:]
    if args and args[0] == "--selftest":
        return selftest()
    result = scan(ROOT)
    hard = {rel: len(v[1]) for rel, v in result.items() if v[1]}
    if args and args[0] == "--update":
        with open(BASELINE, "w", encoding="utf-8") as f:
            f.write("# file\thard-coded corner radius sites (may only shrink)\n")
            for rel in sorted(hard):
                f.write("%s\t%d\n" % (rel, hard[rel]))
        print("radii: baseline written, %d files" % len(hard))
        return 0
    if args and args[0] == "--list":
        for rel in sorted(hard):
            for line, fn, expr in result[rel][1]:
                print("%s:%d %s(%s)" % (rel, line, fn, expr))
    base = read_baseline()
    bad = 0
    for rel in sorted(hard):
        if hard[rel] > base.get(rel, 0):
            print("RATCHET %s: %d hard-coded radii, allowed %d" % (rel, hard[rel], base.get(rel, 0)))
            bad += 1
    for rel in sorted(set(base) - set(hard)):
        print("SHRUNK  %s: 0 < baseline %d (run --update)" % (rel, base[rel]))
    totals = {k: sum(v[0][k] for v in result.values()) for k in ("token", "square", "hard", "derived")}
    print("RADII: token=%d square=%d derived=%d hard=%d files_with_hard=%d ratchet_failures=%d"
          % (totals["token"], totals["square"], totals["derived"], totals["hard"], len(hard), bad))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
