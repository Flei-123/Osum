#!/usr/bin/env python3
"""spec.py <out> <app spec>...: the parts of prepared Linux app roots that can live inside a full system image.

Only the trees an application owns are taken; /bin, /etc and the rest stay the system's own."""
import sys

KEEP = ("/usr/", "/lib64", "/lib/libc.musl-", "/lib/x86_64-linux-gnu", "/etc/fonts", "/etc/gtk-3.0",
        "/etc/xdg", "/etc/ld.so", "/var/cache/fontconfig")


def target_of(line):
    """Path inside the image of one mkfs spec entry (`path=host@mode`, `path->target`, `dir/@mode`)."""
    for separator in ("=", "->", "@"):
        path = line.split(separator, 1)[0]
        if path != line:
            line = path
    return line


def main():
    entries = {}
    for name in sys.argv[2:]:
        with open(name, encoding="utf-8") as spec:
            for line in spec.read().splitlines():
                path = target_of(line)
                if path.startswith(KEEP):
                    entries.setdefault(path.rstrip("/"), line)
    parents = ["/lib64/@755", "/var/@755", "/var/cache/@755"]
    lines = [p for p in parents if p.rstrip("@755").rstrip("/") not in entries] + list(entries.values())
    with open(sys.argv[1], "w", encoding="utf-8") as out:
        out.write("\n".join(lines) + "\n")
    print(f"appdesktop: {len(lines)} entries")


if __name__ == "__main__":
    main()
