import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "bootloader"))
import menucfg  # noqa: E402

DROPPED_BY_MINIMAL = {"fastboot", "disp", "audio", "nic", "jarvis", "crashrestart", "safeauto"}
VARIANTS = {
    "ramroot": ("RAM root", lambda words: words + ["modfs"]),
    "phases": ("boot phases", lambda words: words + ["bootphase"]),
    "minimal": ("minimal words", lambda words: [w for w in words if w not in DROPPED_BY_MINIMAL]),
}


def main():
    path, variant = sys.argv[1], sys.argv[2]
    if variant not in VARIANTS:
        sys.stderr.write("defaultvariant: unknown variant %r (%s)\n" % (variant, " ".join(VARIANTS)))
        return 1
    label, convert = VARIANTS[variant]
    head, entries = menucfg.load(path)
    first = menucfg.map_cmdline(entries[0], convert)
    entries[0] = menucfg.retitle(first, "%s (%s)" % (menucfg.title(first), label))
    menucfg.save(path, head, entries)
    return 0


sys.exit(main())
