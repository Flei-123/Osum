# SPDX-License-Identifier: GPL-2.0-only
"""Count inline asm blocks, raw pointer sites and core-substrate lines per .fi file."""
import json
import os
import re
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "audit"))
import srctree  # noqa: E402

# Kernel areas that hold the privileged substrate (page tables, context switch, IPC, loader).
# Plan target: <= CORE_LINE_TARGET lines once this moves into kernel/core/.
CORE_PREFIXES = ("kernel/mm/", "kernel/arch/", "kernel/sched/", "kernel/sync/", "kernel/ipc/",
                 "kernel/ldr/", "kernel/core.fi", "kernel/kcore.fi")
CORE_LINE_TARGET = 25000

STRING_RE = re.compile(r'"(?:\\.|[^"\\])*"')
ASM_RE = re.compile(r"\basm\(")
# ptr()/peek*/poke*/store<N>/load<N> read or write raw addresses; `unsafe {` is an explicit block.
RAW_RE = re.compile(r"\b(?:ptr|peek\d*|poke\d*|store\d+|load\d+)\(|\bunsafe\s*\{")


def code_lines(text):
    for line in text.split("\n"):
        # Blank string contents first so "//" inside a literal is not taken as a comment.
        code = STRING_RE.sub('""', line).split("//", 1)[0]
        if code.strip():
            yield line, code


def count_file(text):
    asm = raw = lines = 0
    for line, code in code_lines(text):
        lines += 1
        asm += len(ASM_RE.findall(STRING_RE.sub('""', line).split("//", 1)[0]))
        raw += len(RAW_RE.findall(code))
    return asm, raw, lines


def is_core(rel):
    return rel.startswith(CORE_PREFIXES)


def collect(root):
    files = {}
    core_lines = 0
    for rel in srctree.tracked_sources(root):
        asm, raw, lines = count_file(srctree.read_text(root, rel))
        if is_core(rel):
            core_lines += lines
        if asm or raw:
            files[rel] = {"asm": asm, "raw": raw}
    totals = {
        "asm_blocks": sum(f["asm"] for f in files.values()),
        "raw_pointer_sites": sum(f["raw"] for f in files.values()),
        "core_lines": core_lines,
    }
    return {"totals": totals, "files": files}


if __name__ == "__main__":
    json.dump(collect(sys.argv[1] if len(sys.argv) > 1 else "."), sys.stdout, indent=1, sort_keys=True)
    print()
