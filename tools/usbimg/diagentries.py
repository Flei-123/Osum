import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "bootloader"))
import menucfg  # noqa: E402

DROP_WORDS = ("vfs", "audio", "nic", "nsvc=0", "nwait=0", "dhcp", "jarvis")
DEFUSE = ("onehc", "apspin")
TOP_VARIANTS = (
    ("boot phases on screen", ("bootphase",), DEFUSE),
    ("screen log, no splash", ("bootphase", "bsy=0"), DEFUSE),
    ("one USB controller", ("bootphase", "onehc"), DEFUSE),
    ("cores spinning", ("bootphase", "apspin"), DEFUSE),
    ("no fast boot", ("bootphase",), DEFUSE + ("fastboot",)),
    ("USB controllers off", ("bootphase",), DEFUSE + ("usb", "hidgen")),
)
TOP_ANCHOR = "Command line"
VARIANTS = (
    ("no beam sync", ("nobeam",), ()),
    ("one CPU", ("nosmp",), ()),
    ("no network or audio", (), DROP_WORDS),
    ("no beam, one CPU, no network", ("nobeam", "nosmp"), DROP_WORDS),
)


def variant(entry, name, add, drop):
    def change(words):
        words = [w for w in words if w != "safeauto"]
        if drop:
            words = [w for w in words if w not in drop and not w.startswith("nip=")]
        return words + list(add)

    return menucfg.retitle(menucfg.map_cmdline(entry, change), name)


def main():
    path, product = sys.argv[1], sys.argv[2]
    head, entries = menucfg.load(path)
    base = entries[menucfg.find_entry(entries, product)]
    label = lambda text: "%s (diagnose: %s)" % (product, text)
    top = [variant(base, label(text), add, drop) for text, add, drop in TOP_VARIANTS]
    anchor = menucfg.find_entry(entries, TOP_ANCHOR)
    entries[anchor:anchor] = top
    entries += [variant(base, label(text), add, drop) for text, add, drop in VARIANTS]
    menucfg.save(path, head, entries)


main()
