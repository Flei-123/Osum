#!/usr/bin/env python3
"""Static boot word lint: new words must go through the registry, dead words are red.

Rules (see kernel/lib/modes/README.md):
  1. A numeric `const M_*` in kernel/lib/kstate.fi is an ad hoc word. It must be
     listed in tools/bootwords/adhoc.txt (ratchet: the list may only shrink).
  2. Every boot word constant needs a reader outside its definition, its parser
     and its registry table; exceptions live in tools/bootwords/noreader.tsv.
  3. Every registry word carries exactly one category bit.
"""
import os
import re
import sys
from pathlib import Path

ROOT = Path(os.environ.get("BOOTWORDS_ROOT") or Path(__file__).resolve().parents[2])
KERNEL = ROOT / "kernel"
KSTATE = KERNEL / "lib" / "kstate.fi"
MODES = KERNEL / "lib" / "modes"
ADHOC_LIST = ROOT / "tools" / "bootwords" / "adhoc.txt"
NOREADER_LIST = ROOT / "tools" / "bootwords" / "noreader.tsv"
ADHOC_CONST = re.compile(r"^const (M_\w+): u64 = (?:\d+|0x[0-9A-Fa-f]+)\b", re.M)
ALIAS_CONST = re.compile(r"^const (M_\w+): u64 = words_\w+\.M_\w+", re.M)
REGISTRY_CONST = re.compile(r"^const (M_\w+): u64 = \d+", re.M)
EXPORT_BLOCK = re.compile(r"\bexport\s*\{.*?\}", re.S)
TOKEN = re.compile(r"\bM_\w+")
CATEGORIES = ("CAT_DEBUG", "CAT_HWQUIRK", "CAT_FEATURE")
META_LINE = re.compile(r"^static mut meta: \[u64; \d+\] = \[(.*)\]", re.M)


def read(path):
    return path.read_bytes().decode("latin-1")


def read_list(path, column=0):
    if not path.exists():
        return []
    rows = [line.split("\t") for line in read(path).splitlines() if line.strip() and not line.startswith("#")]
    return [row[column].strip() for row in rows]


def reader_lines(text):
    text = EXPORT_BLOCK.sub("", text)
    for line in text.splitlines():
        stripped = line.strip()
        if stripped.startswith(("const M_", "static mut bits")) or "mode_add" in line:
            continue
        yield line


def count_readers(words):
    readers = {word: 0 for word in words}
    for path in KERNEL.rglob("*.fi"):
        for line in reader_lines(read(path)):
            for token in set(TOKEN.findall(line)):
                if token in readers:
                    readers[token] += 1
    return readers


def registry_words():
    words = {}
    for path in sorted(MODES.glob("words_*.fi")):
        text = read(path)
        for name in REGISTRY_CONST.findall(text):
            words[name] = path.name
    return words


def check_categories(problems):
    for path in sorted(MODES.glob("words_*.fi")):
        match = META_LINE.search(read(path))
        if not match:
            problems.append("%s: meta table missing" % path.name)
            continue
        for entry in match.group(1).split(","):
            found = [c for c in CATEGORIES if "kind." + c in entry]
            if len(found) != 1:
                problems.append("%s: meta entry '%s' needs exactly one category (%s)" % (path.name, entry.strip(), ", ".join(CATEGORIES)))


def check_ratchet(adhoc, problems):
    baseline = set(read_list(ADHOC_LIST))
    for name in sorted(adhoc - baseline):
        problems.append("%s is a new ad hoc boot word: add it to a kernel/lib/modes/words_*.fi registry table" % name)
    for name in sorted(baseline - adhoc):
        problems.append("%s left kstate.fi: delete it from tools/bootwords/adhoc.txt" % name)


def check_readers(words, problems):
    allowed = set(read_list(NOREADER_LIST))
    readers = count_readers(words)
    for name in sorted(words):
        if readers[name] == 0 and name not in allowed:
            problems.append("%s has no reader: remove the word or justify it in tools/bootwords/noreader.tsv" % name)
    for name in sorted(allowed - set(words)):
        problems.append("%s in noreader.tsv is not a boot word any more" % name)
    for name in sorted(n for n in allowed if n in readers and readers[n] > 0):
        problems.append("%s in noreader.tsv has a reader now: delete the line" % name)


def main():
    kstate = read(KSTATE)
    adhoc = set(ADHOC_CONST.findall(kstate))
    registry = registry_words()
    problems = []
    check_ratchet(adhoc, problems)
    check_categories(problems)
    check_readers(adhoc | set(ALIAS_CONST.findall(kstate)) | set(registry), problems)
    for line in problems:
        print("FAIL", line)
    print("bootwords check: adhoc=%d registry=%d problems=%d" % (len(adhoc), len(registry), len(problems)))
    return 1 if problems else 0


sys.exit(main())
