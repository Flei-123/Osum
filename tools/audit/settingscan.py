import os
import re

import srctree

CONF_PATH_RE = re.compile(r'"(/etc/[A-Za-z0-9_.-]+)(?:\\0)*"')
PATH_STEM_SUFFIXES = (".conf", ".cfg", ".tsv", ".knobs", ".autostart")


def stem(path):
    name = os.path.basename(path)
    for suffix in PATH_STEM_SUFFIXES:
        if name.endswith(suffix):
            return name[: -len(suffix)]
    return name


def config_users(root, files):
    users = {}
    for rel in files:
        for path in CONF_PATH_RE.findall(srctree.read_text(root, rel)):
            users.setdefault(path, set()).add(rel)
    return users


def multi_store_topics(users):
    # One topic (theme, wlan, ...) stored in more than one /etc file means two
    # sources of truth: the dark-mode bug (/etc/theme vs /etc/theme.conf).
    topics = {}
    for path in users:
        topics.setdefault(stem(path), set()).add(path)
    return {t: sorted(p) for t, p in topics.items() if len(p) > 1}


def scattered_paths(users, min_files=3):
    return {p: sorted(f) for p, f in users.items() if len(f) >= min_files}
