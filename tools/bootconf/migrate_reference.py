import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "bootloader"))
import mkcfg

DROPPED_KEYS = ("timeout ", "default ", "limine ")


def kept_header(old_text):
    kept = []
    for raw in old_text.splitlines():
        line = raw.rstrip(" \t\r")
        if line.startswith("entry "):
            break
        if not line or line.startswith("#") or line.startswith(DROPPED_KEYS):
            continue
        kept.append(line)
    return kept


def migrate(limine_text, old_text):
    timeout, default, entries = mkcfg.parse_limine(limine_text)
    entries = entries[:16]
    if not entries:
        return 1, None
    out = mkcfg.render(timeout, default, entries).split("\n")
    head = out[:2] + kept_header(old_text)
    return 0, "\n".join(head + out[2:])


if __name__ == "__main__":
    lim = open(sys.argv[1], "rb").read().decode("latin1")
    old = open(sys.argv[2], "rb").read().decode("latin1") if os.path.exists(sys.argv[2]) else ""
    status, text = migrate(lim, old)
    if text is not None:
        open(sys.argv[3], "wb").write(text.encode("latin1"))
    print(status)
