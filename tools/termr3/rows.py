import re

ROW = re.compile(r"term: row (\d+) \|(.*)$")
SIZE = re.compile(r"term: size (\d+)x(\d+)")


def read_lines(path):
    return open(path, "rb").read().decode("latin1").splitlines()


def dumps(path):
    out = []
    cur = None
    for line in read_lines(path):
        if SIZE.search(line):
            cur = []
            out.append(cur)
            continue
        m = ROW.search(line)
        if m and cur is not None:
            cur.append((int(m.group(1)), m.group(2)))
    return [d for d in out if d]


def grid_size(path):
    cols = rows = 0
    for line in read_lines(path):
        m = SIZE.search(line)
        if m:
            cols, rows = int(m.group(1)), int(m.group(2))
    return cols, rows
