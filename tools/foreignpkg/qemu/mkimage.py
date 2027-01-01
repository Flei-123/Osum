#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""mkimage.py OUT RUNTIME_TREE PROGRAM: writes a1-demo.AppImage, a2-demo.deb and the mkfs spec of the guest."""
import os
import sys
import tarfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import mkfixtures

RUNTIME_MARKER = "/usr/share/lx/runtime-glibc-debian13.installed"
ENTRY = b"[Desktop Entry]\nName=Deb Demo\nExec=demo-deb\n"


def tree_specs(tree):
    """One mkfs argument per directory, symlink and file of the runtime tree, parents first."""
    for base, dirs, files in os.walk(tree):
        # `@` and `=` are syntax in a spec (mode, host file); such names are only icon variants
        dirs[:] = sorted(d for d in dirs if "@" not in d and "=" not in d)
        below = base[len(tree):]
        for name in list(dirs) + sorted(files):
            host, guest = os.path.join(base, name), below + "/" + name
            if "@" in name or "=" in name:
                continue
            if os.path.islink(host):
                yield guest + "->" + os.readlink(host)
            elif os.path.isdir(host):
                yield guest + "/"
            else:
                yield "%s=%s@%o" % (guest, host, 0o755 if os.stat(host).st_mode & 0o111 else 0o644)


def main(out, tree, program_path):
    with open(program_path, "rb") as handle:
        program = handle.read()
    mkfixtures.appimage(os.path.join(out, "a1-demo.AppImage"), 0o755, program)
    mkfixtures.deb(os.path.join(out, "a2-demo.deb"),
                   [("usr/bin/demo-deb", tarfile.REGTYPE, 0o755, program, ""),
                    ("usr/share/applications/demo.desktop", tarfile.REGTYPE, 0o644, ENTRY, "")], package="deb-demo")
    marker = os.path.join(out, "marker")
    with open(marker, "w", encoding="utf-8") as handle:
        handle.write("gate\n")
    specs = list(tree_specs(tree))
    # /run and /var/log are part of a real image; sign-in creates the session directory and server log there
    for parent in ("/run/", "/var/", "/var/log/", "/usr/", "/usr/share/", "/usr/share/lx/"):
        if parent not in specs:
            specs.insert(0, parent)
    specs.append("%s=%s@644" % (RUNTIME_MARKER, marker))
    ordered = sorted(set(specs), key=lambda s: (s.split("=")[0].split("->")[0].rstrip("/").count("/"), s))
    with open(os.path.join(out, "specs"), "w", encoding="utf-8") as handle:
        handle.write("\n".join(ordered) + "\n")


if __name__ == "__main__":
    main(*sys.argv[1:])
