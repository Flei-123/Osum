import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "bootloader"))
import menucfg  # noqa: E402


def add_word(words, word):
    return words if word in words else words + [word]


def with_vfs(words):
    if "vfs" in words or "osum" not in words:
        return words
    at = words.index("osum") + 1
    return words[:at] + ["vfs"] + words[at:]


def personal_main(words):
    return with_vfs(add_word(add_word(words, "crashrestart"), "safeauto"))


def enable_plugin_board(words):
    if "wmshell" not in words or "wmplug" in words:
        return words
    at = words.index("wmshell")
    return words[:at] + ["wmplug"] + words[at:]


def test(entries, product):
    at = menucfg.find_entry(entries, product)
    main = menucfg.map_cmdline(entries[at], personal_main)
    installer = menucfg.map_cmdline(main, lambda w: add_word(w, "sata"))
    installer = menucfg.retitle(installer, "%s (install to SATA disk)" % product)
    entries[at:at + 1] = [main, installer]
    return [menucfg.map_cmdline(e, enable_plugin_board) for e in entries]


def public(entries, product):
    at = menucfg.find_entry(entries, product)
    main = menucfg.map_cmdline(entries[at], with_vfs)
    installer = menucfg.map_cmdline(main, lambda w: add_word(w, "wigapp=/bin/installer"))
    installer = menucfg.retitle(installer, "Install %s" % product)
    entries[at:at + 1] = [menucfg.retitle(main, "%s Live (try without installing)" % product), installer]
    return entries


PROFILES = {"test": test, "public": public}

if __name__ == "__main__":
    path, product, profile = sys.argv[1:4]
    head, entries = menucfg.load(path)
    if profile in PROFILES:
        entries = PROFILES[profile](entries, product)
    menucfg.save(path, head, entries)
