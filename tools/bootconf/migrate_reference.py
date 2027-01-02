import os
import sys


DROPPED_KEYS = ("timeout ", "default ", "limine ")


# The input format only the one-time migration still reads; kept here so the reference stays independent.
def strip_boot(path):
    for prefix in ("boot():", "boot:///"):
        if path.startswith(prefix):
            path = path[len(prefix):]
    if not path.startswith("/"):
        path = "/" + path
    return path


def parse_limine(text):
    timeout, default, entries, cur = 5, 1, [], None
    for raw in text.splitlines():
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        if line.startswith("/"):
            title = line.lstrip("/").strip()
            cur = {"title": title, "kernel": None, "modules": [], "cmdline": "", "proto": None}
            entries.append(cur)
            continue
        if ":" not in line:
            continue
        key, value = [x.strip() for x in line.split(":", 1)]
        if cur is None:
            if key == "timeout":
                timeout = int(value)
            elif key == "default_entry":
                default = int(value)
            continue
        if key in ("path", "kernel_path"):
            cur["kernel"] = strip_boot(value)
        elif key == "module_path":
            cur["modules"].append(strip_boot(value))
        elif key in ("cmdline", "kernel_cmdline"):
            cur["cmdline"] = value
        elif key == "protocol":
            cur["proto"] = value
    return timeout, default, [e for e in entries if e["kernel"] and e["proto"] == "multiboot1"]


def render(timeout, default, entries):
    out = ["timeout %d" % timeout, "default %d" % (default if 1 <= default <= len(entries) else 1)]
    for e in entries:
        out += ["", "entry %s" % e["title"], "kernel %s" % e["kernel"]]
        out += ["module %s" % m for m in e["modules"]]
        if e["cmdline"]:
            out.append("cmdline %s" % e["cmdline"])
    return "\n".join(out) + "\n"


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
    timeout, default, entries = parse_limine(limine_text)
    entries = entries[:16]
    if not entries:
        return 1, None
    out = render(timeout, default, entries).split("\n")
    head = out[:2] + kept_header(old_text)
    return 0, "\n".join(head + out[2:])


if __name__ == "__main__":
    lim = open(sys.argv[1], "rb").read().decode("latin1")
    old = open(sys.argv[2], "rb").read().decode("latin1") if os.path.exists(sys.argv[2]) else ""
    status, text = migrate(lim, old)
    if text is not None:
        open(sys.argv[3], "wb").write(text.encode("latin1"))
    print(status)
