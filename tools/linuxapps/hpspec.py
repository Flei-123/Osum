#!/usr/bin/env python3
import os
import sys

KEEP_PREFIXES = ("/usr/", "/var/cache/fontconfig", "/etc/fonts", "/etc/gtk-3.0", "/etc/xdg")
KEEP_EXACT = {"/lib/libc.musl-x86_64.so.1->ld-musl-x86_64.so.1"}
SKIP_DIRS = {"/usr/", "/usr/share/"}
# Libraries opened by name belong to the pack wherever they live: /lib is otherwise left to the base system.
DLOPEN_LIST = os.path.join(os.path.dirname(os.path.abspath(__file__)), "firefox-dlopen.txt")


def spec_path(line):
    for sep in ("=", "->", "@"):
        idx = line.find(sep)
        if idx > 0:
            return line[:idx]
    return line


def dlopen_paths():
    with open(DLOPEN_LIST, encoding="utf-8") as handle:
        return {line.strip() for line in handle if line.startswith("/")}


def find_fx_root(lines):
    for line in lines:
        if line.startswith("/usr/lib/libgdk_pixbuf-2.0.so.0.") and "=" in line:
            host = line.split("=", 1)[1].split("@", 1)[0]
            idx = host.find("/usr/lib/")
            if idx > 0:
                return host[:idx]
    return None


def pixbuf_extras(lines):
    fx_root = find_fx_root(lines)
    if fx_root is None:
        print("hpspec: WARNING no custom libgdk_pixbuf in spec")
        return []
    cache = os.path.join(fx_root, "usr/share/mime/mime.cache")
    if not os.path.isfile(cache):
        print("hpspec: WARNING no mime.cache under %s" % fx_root)
        return []
    return ["/usr/share/mime/@755", "/usr/share/mime/mime.cache=%s@644" % cache]


def main(argv):
    spec_in, spec_out, launcher = argv[1], argv[2], argv[3]
    out = []
    dlopened = dlopen_paths()
    for raw in open(spec_in, encoding="utf-8").read().splitlines():
        line = raw.strip()
        if not line:
            continue
        path = spec_path(line)
        if line in KEEP_EXACT or path in dlopened:
            out.append(line)
        elif path in SKIP_DIRS:
            continue
        elif path.startswith(KEEP_PREFIXES) or path in ("/etc/fonts/", "/etc/gtk-3.0/", "/etc/xdg/", "/var/cache/", "/var/cache/fontconfig/"):
            out.append(line)
    out.extend(extra for extra in pixbuf_extras(out) if extra not in out)
    out.append("/bin/fxrun=%s@755" % launcher)
    open(spec_out, "w", encoding="utf-8").write("\n".join(out) + "\n")
    print("hpspec: %d entries" % len(out))


if __name__ == "__main__":
    main(sys.argv)
