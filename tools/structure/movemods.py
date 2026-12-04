#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
# Moves kernel modules listed in a moves TSV and rewrites every reference.
#
#   movemods.py tools/structure/moves/<wave>.tsv [--dry]
#
# Each TSV line: `<old module path> <new module path>`, relative to kernel/, no
# .fi suffix. References are rewritten in dotted (import) and slashed (path)
# form in one pass, so a new path is never rewritten twice.
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
MOVES_DIR = ROOT / "tools" / "structure" / "moves"
FILING = ROOT / "tools" / "structure" / "filing.txt"
SKIP_SUFFIXES = {".png", ".jpg", ".img", ".elf", ".o", ".gz", ".xz", ".bin", ".ttf", ".mb", ".woff2"}


def read_moves(tsv):
    moves = {}
    for line in Path(tsv).read_text().splitlines():
        parts = line.split()
        if len(parts) == 2:
            moves[parts[0]] = parts[1]
    return moves


def build_pattern(moves):
    forms = []
    for old in sorted(moves, key=len, reverse=True):
        forms.append(re.escape(old))
        forms.append(re.escape(old.replace("/", ".")))
    return re.compile(r"(?<![A-Za-z0-9_.])(" + "|".join(forms) + r")(?![A-Za-z0-9_])")


def rewrite_reference(match, moves):
    text = match.group(1)
    dotted = "/" not in text
    old = text.replace(".", "/") if dotted else text
    new = moves[old]
    return new.replace("/", ".") if dotted else new


def tracked_files():
    out = subprocess.run(["git", "ls-files", "-z"], cwd=ROOT, check=True, capture_output=True).stdout
    return [ROOT / name for name in out.decode().split("\0") if name]


def rewrite_files(moves):
    pattern = build_pattern(moves)
    changed = 0
    for path in tracked_files():
        if path.suffix in SKIP_SUFFIXES or path.is_symlink() or not path.is_file():
            continue
        if MOVES_DIR in path.parents:
            continue
        try:
            text = path.read_text(encoding="utf-8")
        except UnicodeDecodeError:
            continue
        new_text = pattern.sub(lambda m: rewrite_reference(m, moves), text)
        if new_text != text:
            path.write_text(new_text, encoding="utf-8")
            changed += 1
    return changed


def update_filing(moves):
    lines = []
    for line in FILING.read_text().splitlines():
        parts = line.split()
        key = f"{parts[0]}/{parts[1]}" if len(parts) == 2 and not line.startswith("#") else None
        if key in moves:
            line = f"{moves[key].rsplit('/', 1)[0]} {parts[1]}"
        lines.append(line)
    FILING.write_text("\n".join(lines) + "\n")


def move_files(moves):
    for old, new in moves.items():
        source = ROOT / "kernel" / (old + ".fi")
        target = ROOT / "kernel" / (new + ".fi")
        if not source.is_file():
            sys.exit(f"movemods: missing source {source}")
        target.parent.mkdir(parents=True, exist_ok=True)
        subprocess.run(["git", "mv", str(source), str(target)], cwd=ROOT, check=True)


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    moves = read_moves(sys.argv[1])
    if "--dry" in sys.argv:
        print(f"movemods: {len(moves)} moves (dry run)")
        return
    move_files(moves)
    print(f"movemods: {len(moves)} files moved, {rewrite_files(moves)} files rewritten")
    update_filing(moves)


main()
