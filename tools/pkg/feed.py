import hashlib
import os

import keys
import manifest
import opkfile

INDEX_NAME = "INDEX"
SIG_SUFFIX = ".sig"
ARCH = "x86_64"


class FeedError(Exception):
    pass


def package_file_name(meta):
    return "%s-%s.opk" % (meta["name"], meta["version"])


def write_package(feed_dir, meta, entries, seed):
    errors = manifest.validate(meta, entries)
    if errors:
        raise FeedError("; ".join(errors))
    raw = opkfile.pack(meta, entries)
    path = os.path.join(feed_dir, package_file_name(meta))
    with open(path, "wb") as handle:
        handle.write(raw)
    with open(path + SIG_SUFFIX, "wb") as handle:
        handle.write(keys.sign(seed, raw))
    return path


def index_line(path):
    with open(path, "rb") as handle:
        raw = handle.read()
    meta, _ = opkfile.unpack(raw)
    return "\t".join([
        meta["name"], meta["version"], hashlib.sha256(raw).hexdigest(),
        str(len(raw)), os.path.basename(path), meta.get("arch", ARCH), manifest.package_type(meta),
    ])


def read_index(feed_dir):
    rows = {}
    with open(os.path.join(feed_dir, INDEX_NAME)) as handle:
        for line in handle:
            cols = line.rstrip("\n").split("\t")
            if len(cols) >= 7:
                rows[cols[0]] = cols
    return rows


def write_index(feed_dir, seed):
    packages = sorted(n for n in os.listdir(feed_dir) if n.endswith(".opk"))
    text = "".join(index_line(os.path.join(feed_dir, n)) + "\n" for n in packages)
    path = os.path.join(feed_dir, INDEX_NAME)
    with open(path, "w") as handle:
        handle.write(text)
    with open(path + SIG_SUFFIX, "wb") as handle:
        handle.write(keys.sign(seed, text.encode()))
    return len(packages)


def verify_feed(feed_dir, public):
    problems = []
    index_path = os.path.join(feed_dir, INDEX_NAME)
    with open(index_path, "rb") as handle:
        text = handle.read()
    with open(index_path + SIG_SUFFIX, "rb") as handle:
        if not keys.verify(public, text, handle.read()):
            return ["index signature wrong"]
    for cols in read_index(feed_dir).values():
        problems += verify_entry(feed_dir, cols, public)
    return problems


def verify_entry(feed_dir, cols, public):
    path = os.path.join(feed_dir, cols[4])
    with open(path, "rb") as handle:
        raw = handle.read()
    if hashlib.sha256(raw).hexdigest() != cols[2]:
        return [cols[0] + ": hash differs from the index"]
    with open(path + SIG_SUFFIX, "rb") as handle:
        if not keys.verify(public, raw, handle.read()):
            return [cols[0] + ": signature wrong"]
    meta, entries = opkfile.unpack(raw)
    if manifest.package_type(meta) != cols[6]:
        return [cols[0] + ": type differs from the index"]
    return [cols[0] + ": " + e for e in manifest.validate(meta, entries)]
