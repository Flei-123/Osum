# SPDX-License-Identifier: GPL-2.0-only
"""Build tiny real .deb and AppImage files for the gate (no network, no committed binaries)."""
import io
import os
import struct
import subprocess
import tarfile

DESKTOP = ("[Desktop Entry]\nType=Application\nName=%s\nComment=Fixture app\nExec=%s %%F\nIcon=%s\n"
           "Categories=Utility;\nMimeType=text/x-fixture;\n")


def write(path, data, mode=0o644):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb" if isinstance(data, bytes) else "w") as handle:
        handle.write(data)
    os.chmod(path, mode)


def make_deb(out, name="fixapp", depends="libc6 (>= 2.29), libgtk-3-0", arch="amd64", extra_files=(), desktop=True, scripts=()):
    tree = out + ".tree"
    write(os.path.join(tree, "usr/bin", name), "#!/bin/sh\necho fix\n", 0o755)
    write(os.path.join(tree, "usr/share/icons/hicolor/scalable/apps", name + ".svg"), "<svg xmlns='http://www.w3.org/2000/svg'/>")
    if desktop:
        write(os.path.join(tree, "usr/share/applications", name + ".desktop"), DESKTOP % (name.title(), name, name))
    for rel in extra_files:
        write(os.path.join(tree, rel), "x")
    for script in scripts:
        write(os.path.join(tree, "DEBIAN", script), "#!/bin/sh\nexit 0\n", 0o755)
    control = "Package: %s\nVersion: 1.2-3\nArchitecture: %s\nMaintainer: t <t@example.org>\nDepends: %s\nDescription: fixture\n" % (name, arch, depends)
    write(os.path.join(tree, "DEBIAN/control"), control)
    subprocess.run(["dpkg-deb", "--build", "-Zxz", "--root-owner-group", tree, out], check=True, capture_output=True)
    return out


def make_appimage(out, name="Hello", elf_source="/bin/true"):
    app = out + ".AppDir"
    write(os.path.join(app, "AppRun"), "#!/bin/sh\nexec \"$(dirname \"$0\")/usr/bin/run\"\n", 0o755)
    write(os.path.join(app, "usr/bin/run"), "#!/bin/sh\necho hi\n", 0o755)
    write(os.path.join(app, name.lower() + ".desktop"), DESKTOP % (name, "run", name.lower()))
    write(os.path.join(app, name.lower() + ".svg"), "<svg xmlns='http://www.w3.org/2000/svg'/>")
    squash = out + ".sqsh"
    subprocess.run(["mksquashfs", app, squash, "-noappend", "-quiet"], check=True, capture_output=True)
    with open(elf_source, "rb") as handle:
        blob = bytearray(handle.read())
    blob[8:11] = b"AI\x02"
    shoff = struct.unpack_from("<Q", blob, 0x28)[0]
    entsize, num = struct.unpack_from("<HH", blob, 0x3A)
    end = shoff + entsize * num
    with open(squash, "rb") as handle:
        write(out, bytes(blob[:end]) + handle.read(), 0o755)
    return out


def rewrite_tar_member(src_deb, dest_deb, new_name):
    """Copy a deb but rename the first data.tar member (for path-escape mutants)."""
    import fa_deb
    with open(src_deb, "rb") as handle:
        members = fa_deb.read_ar(handle.read())
    data_name = fa_deb.member_named(members, "data.tar")
    tar = tarfile.open(fileobj=io.BytesIO(fa_deb.decompress(data_name, members[data_name])))
    buf = io.BytesIO()
    with tarfile.open(fileobj=buf, mode="w") as out:
        info = tarfile.TarInfo(new_name)
        info.size = 1
        out.addfile(info, io.BytesIO(b"x"))
        for member in tar.getmembers():
            out.addfile(member, tar.extractfile(member) if member.isreg() else None)
    import lzma
    members[data_name] = lzma.compress(buf.getvalue())
    with open(dest_deb, "wb") as handle:
        handle.write(fa_deb.AR_MAGIC)
        for name, data in members.items():
            header = ("%-16s%-12d%-6d%-6d%-8s%-10d`\n" % (name + "/", 0, 0, 0, "100644", len(data))).encode()
            handle.write(header + data + (b"\n" if len(data) & 1 else b""))
