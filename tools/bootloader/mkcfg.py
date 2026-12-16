#!/usr/bin/env python3
import sys

import menucfg

OPTION_KEYS = {
    "--timeout": "timeout",
    "--menu": "menu",
    "--keywait": "keywait",
    "--logo": "logo",
    "--resolution": "resolution",
    "--anim": "bootanim",
    "--lang": "lang",
}
USAGE = ("usage: mkcfg.py <in osboot.cfg> <out osboot.cfg> [--timeout N] [--resolution WxH] "
         "[--menu hidden|shown] [--keywait MS] [--logo PATH] [--anim NAME] [--lang CODE] [--entries N]\n")


def set_option(head, key, value):
    kept = [line for line in head if line.split(" ", 1)[0] != key]
    return kept + ["%s %s" % (key, value)]


def clamp_default(head, count):
    current = next((int(l.split()[1]) for l in head if l.startswith("default ")), 1)
    value = current if 1 <= current <= count else 1
    return set_option(head, "default", value)


def main(argv):
    if len(argv) < 3:
        sys.stderr.write(USAGE)
        return 2
    head, entries = menucfg.load(argv[1])
    rest = argv[3:]
    while rest:
        flag = rest.pop(0)
        if flag == "--entries":
            entries = entries[:int(rest.pop(0))]
        elif flag in OPTION_KEYS:
            head = set_option(head, OPTION_KEYS[flag], rest.pop(0))
        else:
            sys.stderr.write(USAGE)
            return 2
    if not entries:
        sys.stderr.write("mkcfg: no entry in %s\n" % argv[1])
        return 1
    menucfg.save(argv[2], clamp_default(head, len(entries)), entries)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
