import os
import shutil
import time

import feed
import keys
import manifest

BACKUP_DIR = ".backup"
PACKAGE_SUFFIXES = (".opk", ".opk" + feed.SIG_SUFFIX)


class PublishError(Exception):
    pass


def channel_dir(root, channel):
    if channel not in manifest.CHANNELS:
        raise PublishError("unknown channel: " + channel)
    return os.path.join(root, channel)


def read_bytes(path):
    with open(path, "rb") as handle:
        return handle.read()


def source_files(source):
    names = sorted(n for n in os.listdir(source) if n.endswith(PACKAGE_SUFFIXES))
    packages = [n for n in names if n.endswith(".opk")]
    for name in packages:
        if name + feed.SIG_SUFFIX not in names:
            raise PublishError(name + ": signature file missing")
    return names


def plan(source, target):
    added = []
    for name in source_files(source):
        existing = os.path.join(target, name)
        if not os.path.exists(existing):
            added.append(name)
        elif read_bytes(existing) != read_bytes(os.path.join(source, name)):
            raise PublishError(name + ": number already published with other content")
    return added


def backup(root, channel, target):
    stamp = time.strftime("%Y%m%d-%H%M%S")
    path = os.path.join(root, BACKUP_DIR, channel + "-" + stamp)
    serial = 0
    while os.path.exists(path + "-%02d" % serial):
        serial += 1
    path = path + "-%02d" % serial
    if os.path.isdir(target):
        shutil.copytree(target, path)
    else:
        os.makedirs(path)
    return path


def apply_plan(source, target, added, seed):
    os.makedirs(target, exist_ok=True)
    for name in added:
        shutil.copy2(os.path.join(source, name), os.path.join(target, name))
    feed.write_index(target, seed)
    problems = feed.verify_feed(target, keys.public_key(seed))
    if problems:
        raise PublishError("; ".join(problems))


def restore(saved, target):
    shutil.rmtree(target, ignore_errors=True)
    shutil.copytree(saved, target)


def publish(source, root, channel, seed, apply):
    target = channel_dir(root, channel)
    added = plan(source, target)
    if not apply:
        return added, None
    saved = backup(root, channel, target)
    try:
        apply_plan(source, target, added, seed)
    except Exception:
        restore(saved, target)
        raise
    return added, saved


def latest_backup(root, channel):
    base = os.path.join(root, BACKUP_DIR)
    names = sorted(n for n in os.listdir(base) if n.startswith(channel + "-")) if os.path.isdir(base) else []
    if not names:
        raise PublishError("no backup for channel " + channel)
    return os.path.join(base, names[-1])


def rollback(root, channel):
    saved = latest_backup(root, channel)
    restore(saved, channel_dir(root, channel))
    return saved
