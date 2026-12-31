#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Good and hostile .deb / AppImage files for run.sh: mkfixtures.py <out dir>."""
import io
import os
import struct
import subprocess
import sys
import tarfile
import tempfile

PROGRAM = ("usr/bin/demo", tarfile.REGTYPE, 0o755, b"#!/bin/sh\necho demo\n", "")
ENTRY = b"[Desktop Entry]\nName=Demo App\nComment=A demo\nExec=demo --flag %U\n[Desktop Action x]\nName=Wrong\n"
GOOD = [PROGRAM, ("usr/share/applications/demo.desktop", tarfile.REGTYPE, 0o644, ENTRY, "")]
HOSTILE = {
    "dotdot": [("usr/../../escape", tarfile.REGTYPE, 0o644, b"x", "")],
    "absolute": [("/etc/escape", tarfile.REGTYPE, 0o644, b"x", "")],
    "chardev": [("usr/null", tarfile.CHRTYPE, 0o666, b"", "")],
    "fifo": [("usr/pipe", tarfile.FIFOTYPE, 0o644, b"", "")],
    "setuid": [("usr/bin/su", tarfile.REGTYPE, 0o4755, b"x", "")],
    "setgid": [("usr/bin/sg", tarfile.REGTYPE, 0o2755, b"x", "")],
    "linkout": [("usr/l", tarfile.SYMTYPE, 0o777, b"", "../../../etc/passwd")],
    "linkabs": [("usr/l", tarfile.SYMTYPE, 0o777, b"", "/etc/passwd")],
}


def tar_bytes(entries):
    out = io.BytesIO()
    with tarfile.open(fileobj=out, mode="w", format=tarfile.GNU_FORMAT) as tar:
        for name, kind, mode, data, link in entries:
            info = tarfile.TarInfo(name)
            info.type, info.mode, info.size, info.linkname = kind, mode, len(data), link
            tar.addfile(info, io.BytesIO(data))
    return out.getvalue()


def ar_member(name, data):
    header = "%-16s%-12d%-6d%-6d%-8s%-10d`\n" % (name, 0, 0, 0, "100644", len(data))
    return header.encode() + data + b"\n" * (len(data) & 1)


def deb(path, entries, package="demo", marker="/nonexistent"):
    control = ("Package: %s\nVersion: 1.2\nMaintainer: Demo <d@example.org>\n" % package).encode()
    script = ("#!/bin/sh\ntouch %s\n" % marker).encode()
    meta = [("control", tarfile.REGTYPE, 0o644, control, ""), ("postinst", tarfile.REGTYPE, 0o755, script, ""),
            ("preinst", tarfile.REGTYPE, 0o755, script, "")]
    with open(path, "wb") as handle:
        handle.write(b"!<arch>\n" + ar_member("debian-binary", b"2.0\n") + ar_member("control.tar", tar_bytes(meta))
                     + ar_member("data.tar", tar_bytes(entries)))


def elf_stub():
    """A 64 byte ELF header with the AppImage magic and an empty section table right behind it."""
    head = bytearray(64)
    head[:11] = b"\x7fELF\x02\x01\x01\x00AI\x02"
    struct.pack_into("<Q", head, 40, 64)
    return bytes(head)


def appimage(path, mode, program=b"#!/bin/sh\necho demo\n"):
    with tempfile.TemporaryDirectory() as work:
        root = os.path.join(work, "root")
        os.makedirs(root)
        with open(os.path.join(root, "AppRun"), "wb") as handle:
            handle.write(program)
        os.chmod(os.path.join(root, "AppRun"), mode)
        image = os.path.join(work, "image.sqfs")
        subprocess.run(["mksquashfs", root, image, "-noappend", "-quiet", "-no-progress"], check=True,
                       stdout=subprocess.DEVNULL)
        with open(path, "wb") as out, open(image, "rb") as handle:
            out.write(elf_stub() + handle.read())


def main(out):
    deb(os.path.join(out, "good.deb"), GOOD, marker=os.path.join(out, "script-ran"))
    for name, entries in HOSTILE.items():
        deb(os.path.join(out, name + ".deb"), GOOD + entries)
    deb(os.path.join(out, "badname.deb"), GOOD, package="../..")
    deb(os.path.join(out, "noentry.deb"), [PROGRAM], package="noentry")
    appimage(os.path.join(out, "good.AppImage"), 0o755)
    appimage(os.path.join(out, "setuid.AppImage"), 0o4755)
    with open(os.path.join(out, "good.deb"), "rb") as handle:
        blob = handle.read()
    with open(os.path.join(out, "truncated.deb"), "wb") as handle:
        handle.write(blob[:len(blob) // 2])
    with open(os.path.join(out, "text.deb"), "wb") as handle:
        handle.write(b"just text\n")


if __name__ == "__main__":
    main(sys.argv[1])
