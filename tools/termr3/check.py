import re
import sys

ROW = re.compile(rb"term: row (\d+) \|(.*)")
TABS = re.compile(rb"term: tabs (\d+) \| ?(\d+)")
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


def tab_states(data):
    seq = []
    for m in TABS.finditer(data):
        st = (int(m.group(1)), int(m.group(2)))
        if not seq or seq[-1] != st:
            seq.append(st)
    return seq


def has_in_order(seq, wanted):
    it = iter(seq)
    return all(any(w == x for x in it) for w in wanted)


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
    seq = tab_states(data)
    print("TABS=%s" % seq)
    opened = has_in_order(seq, [(1, 0), (2, 1), (2, 0), (3, 2)])
    closed = has_in_order(seq, [(3, 2), (2, 1)]) and seq[-1][0] == 1
    two = any(b"TWO-r3" in b"\n".join(s) for s in snaps)
    print("TABS_OPEN=%d" % opened)
    print("TABS_CLOSE=%d" % closed)
    print("SECOND_SESSION_TEXT=%d" % two)
    return 0 if marker and echoed and opened and closed and two else 1


sys.exit(main())
