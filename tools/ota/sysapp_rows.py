import os

import listdoc

APP_KIND = "sysapp"
GZ_KIND = "sysgz"
KERNEL_NAME = "kernel"


RETIRED_PATH = os.path.join(os.path.dirname(os.path.abspath(__file__)), "sysapp-retired.txt")


def retired_names():
    if not os.path.isfile(RETIRED_PATH):
        return set()
    return {line.strip() for line in open(RETIRED_PATH, encoding="ascii") if line.strip()}


def read_rows(feed_dir):
    text_name = listdoc.STYLES["legacy"]["files"][0]
    path = os.path.join(feed_dir, text_name)
    if not os.path.isfile(path):
        return []
    rows = open(path, "rb").read().decode("ascii").splitlines()
    return [r for r in rows[3:] if r]


def carried_rows(feed_dir):
    rows = read_rows(feed_dir)
    retired = retired_names()
    apps = {r.split("\t")[1] for r in rows if r.split("\t")[0] == APP_KIND} - retired
    kept = []
    for row in rows:
        fields = row.split("\t")
        if fields[0] == APP_KIND and fields[1] not in retired:
            kept.append(row)
        elif fields[0] == GZ_KIND and fields[1] in apps and fields[1] != KERNEL_NAME:
            kept.append(row)
    return kept
