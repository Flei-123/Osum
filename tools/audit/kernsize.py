import argparse
import os
import re
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import srctree  # noqa: E402

# Firn emits `_F0.<module>__<function>`; symbols carry no size, so a
# function's size is the distance to the next text symbol.
TEXT_RE = re.compile(r"^([0-9a-f]+) [tT] (\S+)$")
FIRN_RE = re.compile(r"^_F\d+\.(\w+?)__\w+$")


def text_sizes(elf):
    out = subprocess.run(["nm", "-n", elf], capture_output=True, text=True, check=True).stdout
    rows = []
    for line in out.splitlines():
        match = TEXT_RE.match(line)
        if match:
            firn = FIRN_RE.match(match.group(2))
            rows.append((int(match.group(1), 16), firn.group(1) if firn else "(asm)"))
    end = text_end(elf)
    rows = [r for r in rows if r[0] < end] + [(end, "(end)")]
    sizes = {}
    for (addr, module), (next_addr, _) in zip(rows, rows[1:]):
        sizes[module] = sizes.get(module, 0) + next_addr - addr
    return sizes


def text_end(elf):
    # .utext starts on a 2 MiB boundary; without this cap the padding counts as code.
    out = subprocess.run(["readelf", "-SW", elf], capture_output=True, text=True, check=True).stdout
    for line in out.splitlines():
        cols = line.replace("[ ", "[").split()
        if len(cols) > 5 and cols[1] == ".text":
            return int(cols[3], 16) + int(cols[5], 16)
    sys.exit(f"kernsize: {elf} has no .text section")


def module_paths(root, files):
    paths = {}
    for rel in files:
        paths.setdefault(os.path.basename(rel)[:-3], rel)
    return paths


def by_subsystem(root, elf):
    paths = module_paths(root, srctree.import_closure(root))
    totals = {}
    for module, size in text_sizes(elf).items():
        rel = paths.get(module)
        key = srctree.subsystem(rel) if rel else f"(unmapped:{module})"
        totals[key] = totals.get(key, 0) + size
    return totals


def main():
    parser = argparse.ArgumentParser(description="kernel .text size per subsystem from osum.mb.elf")
    parser.add_argument("elf")
    parser.add_argument("--root", default=".")
    args = parser.parse_args()
    if not os.path.isfile(args.elf):
        sys.exit(f"kernsize: no such ELF: {args.elf}")
    totals = by_subsystem(args.root, args.elf)
    whole = sum(totals.values())
    for key, size in sorted(totals.items(), key=lambda kv: -kv[1]):
        print(f"{size // 1024:8d} KiB {100 * size // whole:3d}%  {key}")
    print(f"{whole // 1024:8d} KiB total (.text symbols)")


if __name__ == "__main__":
    main()
