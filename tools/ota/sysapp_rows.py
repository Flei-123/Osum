import os

import listdoc

APP_KIND = "sysapp"
GZ_KIND = "sysgz"
KERNEL_NAME = "kernel"


def read_rows(feed_dir):
    text_name = listdoc.STYLES["legacy"]["files"][0]
    path = os.path.join(feed_dir, text_name)
    if not os.path.isfile(path):
        return []
    rows = open(path, "rb").read().decode("ascii").splitlines()
    return [r for r in rows[3:] if r]


def carried_rows(feed_dir):
    rows = read_rows(feed_dir)
    apps = {r.split("\t")[1] for r in rows if r.split("\t")[0] == APP_KIND}
    kept = []
    for row in rows:
        fields = row.split("\t")
        if fields[0] == APP_KIND:
            kept.append(row)
        elif fields[0] == GZ_KIND and fields[1] in apps and fields[1] != KERNEL_NAME:
            kept.append(row)
    return kept
