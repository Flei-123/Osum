# SPDX-License-Identifier: GPL-2.0-only
"""Read a .deb: ar container, control fields, data tarball."""
import bz2
import gzip
import io
import lzma
import subprocess
import tarfile

AR_MAGIC = b"!<arch>\n"
AR_HEADER_LEN = 60
ARCH_OK = ("amd64", "all")


class DebError(Exception):
    pass


def read_ar(blob):
    if not blob.startswith(AR_MAGIC):
        raise DebError("not an ar archive (missing !<arch> magic)")
    members = {}
    pos = len(AR_MAGIC)
    while pos + AR_HEADER_LEN <= len(blob):
        header = blob[pos:pos + AR_HEADER_LEN]
        if header[58:60] != b"`\n":
            raise DebError("corrupt ar member header at offset %d" % pos)
        name = header[:16].decode("ascii", "replace").strip().rstrip("/")
        try:
            size = int(header[48:58].decode("ascii").strip())
        except ValueError:
            raise DebError("corrupt ar member size at offset %d" % pos)
        pos += AR_HEADER_LEN
        if pos + size > len(blob):
            raise DebError("ar member %s is truncated" % name)
        members[name] = blob[pos:pos + size]
        pos += size + (size & 1)  # members are 2-byte aligned
    return members


def decompress(name, data):
    if name.endswith(".gz"):
        return gzip.decompress(data)
    if name.endswith(".xz"):
        return lzma.decompress(data)
    if name.endswith(".bz2"):
        return bz2.decompress(data)
    if name.endswith(".zst"):
        # No zstd module in the stdlib; the CLI is the portable fallback.
        run = subprocess.run(["zstd", "-dc"], input=data, capture_output=True)
        if run.returncode != 0:
            raise DebError("zstd failed: %s" % run.stderr.decode("utf-8", "replace")[:200])
        return run.stdout
    return data


def member_named(members, prefix):
    for name in members:
        if name.startswith(prefix + "."):
            return name
    if prefix in members:
        return prefix
    raise DebError("deb has no %s member" % prefix)


def parse_control(text):
    fields, key = {}, None
    for line in text.splitlines():
        if line[:1] in (" ", "\t") and key:
            fields[key] += "\n" + line.strip()
        elif ":" in line:
            key, value = line.split(":", 1)
            fields[key.strip()] = value.strip()
    return fields


def parse_depends(value):
    """'a (>= 1), b | c' -> [[('a', '>= 1')], [('b', ''), ('c', '')]]"""
    groups = []
    for group in filter(None, (g.strip() for g in value.split(","))):
        alts = []
        for alt in group.split("|"):
            name, _, rest = alt.strip().partition("(")
            alts.append((name.strip().split(":")[0], rest.rstrip(")").strip()))
        groups.append(alts)
    return groups


class Deb:
    def __init__(self, path):
        with open(path, "rb") as handle:
            members = read_ar(handle.read())
        control_name = member_named(members, "control.tar")
        data_name = member_named(members, "data.tar")
        control = tarfile.open(fileobj=io.BytesIO(decompress(control_name, members[control_name])))
        raw = control.extractfile(next(m for m in control.getmembers() if m.name.lstrip("./") == "control"))
        self.control = parse_control(raw.read().decode("utf-8", "replace"))
        self.scripts = sorted(m.name.lstrip("./") for m in control.getmembers()
                              if m.name.lstrip("./") in ("preinst", "postinst", "prerm", "postrm"))
        self.data = decompress(data_name, members[data_name])

    def tar(self):
        return tarfile.open(fileobj=io.BytesIO(self.data))

    def depends(self):
        return parse_depends(self.control.get("Depends", "") + "," + self.control.get("Pre-Depends", ""))
