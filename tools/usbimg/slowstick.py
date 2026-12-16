import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "bootloader"))
import menucfg  # noqa: E402

WORD = "nomscrun"
LABEL = "slow stick reads"


def main():
    path, product = sys.argv[1], sys.argv[2]
    head, entries = menucfg.load(path)
    at = menucfg.find_entry(entries, product)
    entry = menucfg.map_cmdline(entries[at], lambda words: words + [WORD])
    entries.insert(at + 1, menucfg.retitle(entry, "%s (%s)" % (product, LABEL)))
    menucfg.save(path, head, entries)


main()
