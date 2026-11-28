import hashlib
import os
import struct

MAGIC = b"OPKG0001"
HEADER = 64
KIND_DIR = 100
KIND_FILE = 102
MAX_NAME = 127


class OpkError(Exception):
    pass


def build_archive(entries):
    out = bytearray()
    for name, kind, mode, data in sorted(entries, key=lambda e: e[0]):
        raw = name.encode()
        if not raw or len(raw) > MAX_NAME:
            raise OpkError("bad entry name: %r" % name)
        out += struct.pack("<BHH", kind, mode, len(raw)) + raw
        out += struct.pack("<Q", len(data)) + data
    return bytes(out)


def parse_archive(data):
    entries = []
    at = 0
    while at < len(data):
        if at + 5 > len(data):
            raise OpkError("archive cut off in an entry header")
        kind, mode, name_len = struct.unpack_from("<BHH", data, at)
        at += 5
        if at + name_len + 8 > len(data):
            raise OpkError("archive cut off in an entry name")
        name = data[at:at + name_len].decode()
        at += name_len
        (size,) = struct.unpack_from("<Q", data, at)
        at += 8
        if at + size > len(data):
            raise OpkError("archive cut off in entry data")
        entries.append((name, kind, mode, data[at:at + size]))
        at += size
    return entries


def archive_from_dir(root):
    entries = []
    for base, dirs, files in os.walk(root):
        rel = os.path.relpath(base, root)
        if rel != ".":
            entries.append((rel.replace(os.sep, "/"), KIND_DIR, 0o755, b""))
        for name in files:
            path = os.path.join(base, name)
            rel_file = os.path.relpath(path, root).replace(os.sep, "/")
            mode = 0o755 if os.access(path, os.X_OK) else 0o644
            with open(path, "rb") as handle:
                entries.append((rel_file, KIND_FILE, mode, handle.read()))
    return entries


def meta_text(meta):
    lines = []
    for key in sorted(meta):
        value = meta[key]
        values = value if isinstance(value, list) else [value]
        for item in sorted(values):
            lines.append("%s=%s" % (key, item))
    return ("\n".join(lines) + "\n").encode()


def pack(meta, entries):
    meta_bytes = meta_text(meta)
    payload = build_archive(entries)
    digest = hashlib.sha256(meta_bytes + payload).digest()
    head = MAGIC + struct.pack("<QQ", len(meta_bytes), len(payload))
    head += digest
    head += bytes(HEADER - len(head))
    return head + meta_bytes + payload


def parse_meta(text):
    meta = {}
    for line in text.decode().split("\n"):
        if not line:
            continue
        key, _, value = line.partition("=")
        if key in ("braucht", "handle"):
            meta.setdefault(key, []).append(value)
        else:
            meta[key] = value
    return meta


def unpack(raw):
    if len(raw) < HEADER or raw[:8] != MAGIC:
        raise OpkError("not an OPKG file")
    meta_len, payload_len = struct.unpack_from("<QQ", raw, 8)
    if HEADER + meta_len + payload_len != len(raw):
        raise OpkError("lengths in the header do not match")
    body = raw[HEADER:]
    if hashlib.sha256(body).digest() != raw[24:56]:
        raise OpkError("checksum wrong")
    meta = parse_meta(body[:meta_len])
    return meta, parse_archive(body[meta_len:])


def read(path):
    with open(path, "rb") as handle:
        return unpack(handle.read())
