import re
import sys

ROW = re.compile(rb"term: row (\d+) \|(.*)")
SIZE = re.compile(rb"term: size (\d+)x(\d+)")


def last_snapshot(data):
    snaps = []
    cur = None
    for line in data.splitlines():
        if SIZE.search(line):
            cur = []
            snaps.append(cur)
            continue
        m = ROW.search(line)
        if m and cur is not None:
            cur.append(m.group(2).strip())
    return snaps


def main():
    data = open(sys.argv[1], "rb").read()
    snaps = last_snapshot(data)
    sizes = SIZE.findall(data)
    print("snapshots=%d" % len(snaps))
    if sizes:
        print("size=%sx%s" % (sizes[-1][0].decode(), sizes[-1][1].decode()))
    joined = [b"\n".join(s) for s in snaps]
    marker = any(b"r3-marker-ok" in j for j in joined)
    echoed = any(len([r for r in s if b"r3-marker-ok" in r]) >= 2 for s in snaps)
    print("MARKER=%d" % marker)
    print("ECHOED=%d" % echoed)
    for j in joined[-1:]:
        for r in j.split(b"\n")[:6]:
            print("  " + r.decode("latin1"))
    return 0 if marker and echoed else 1


sys.exit(main())
