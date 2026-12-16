import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "bootloader"))
import menucfg  # noqa: E402

MODULE_PREFIX = "module "
STICK_ONLY_TITLES = (" (RAM root)", " (try without installing)")
STICK_ONLY_WORDS = ("sata",)
STICK_ONLY_WORD_PREFIXES = ("wigapp=",)


def words_of(entry):
    return [w for line in entry if menucfg.is_cmdline(line) for w in menucfg.cmdline_words(line)]


def is_stick_only(entry):
    if any(menucfg.title(entry).endswith(t) for t in STICK_ONLY_TITLES):
        return True
    words = words_of(entry)
    return any(w in STICK_ONLY_WORDS or w.startswith(STICK_ONLY_WORD_PREFIXES) for w in words)


def to_disk_entry(entry):
    kept = [line for line in entry if not line.startswith(MODULE_PREFIX)]
    return menucfg.map_cmdline(kept, lambda words: [w for w in words if w != "modfs"])


def transform(head, entries):
    return head, [to_disk_entry(e) for e in entries if not is_stick_only(e)]


if __name__ == "__main__":
    menucfg.save(sys.argv[2], *transform(*menucfg.load(sys.argv[1])))
