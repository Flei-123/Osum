#!/usr/bin/env python3
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "bootloader"))
import menucfg  # noqa: E402


def load_rules(kind):
    out = []
    with open(os.path.join(HERE, 'devparts.conf')) as handle:
        for line in handle:
            key, _, value = line.rstrip('\n').partition(' ')
            if key == kind and value:
                out.append(value)
    return out


def filter_menu(head, entries):
    patterns = load_rules('entry')
    words = set(load_rules('word'))
    kept = [e for e in entries if not any(p in menucfg.title(e) for p in patterns)]
    strip = lambda cmd_words: [w for w in cmd_words if w not in words]
    return head, [menucfg.map_cmdline(e, strip) for e in kept]


def main(argv):
    head, entries = menucfg.load(argv[1])
    menucfg.save(argv[1], *filter_menu(head, entries))
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
