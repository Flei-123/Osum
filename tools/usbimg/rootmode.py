import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "bootloader"))
import menucfg  # noqa: E402

RAM_SUFFIX = " (RAM root)"


def drop_modfs(words):
    return [w for w in words if w != "modfs"]


def partition_root_entry(entry):
    return menucfg.map_cmdline(entry, drop_modfs)


def ram_root_entry(entry):
    return menucfg.retitle(entry, menucfg.title(entry) + RAM_SUFFIX)


def transform(head, entries):
    if not entries:
        return head, entries
    first = entries[0]
    return head, [partition_root_entry(first)] + entries[1:] + [ram_root_entry(first)]


if __name__ == "__main__":
    menucfg.save(sys.argv[1], *transform(*menucfg.load(sys.argv[1])))
