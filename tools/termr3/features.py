import re
import sys

ROW = re.compile(rb"term: row (\d+) \|(.*)")
SIZE = re.compile(rb"term: size (\d+)x(\d+)")
VIEW = re.compile(rb"term: view (\d+) \| ?(\d+)")
SEL = re.compile(rb"term: sel \|(.*)")
TABS = re.compile(rb"term: tabs (\d+) \| ?(\d+)")

ok = bad = 0


def chk(cond, msg):
    global ok, bad
    if cond:
        ok += 1
        print("  OK    " + msg)
    else:
        bad += 1
        print("  FAIL  " + msg)


def main():
    data = open(sys.argv[1], "rb").read()
    views = [(int(m.group(1)), int(m.group(2))) for m in VIEW.finditer(data)]
    sels = [m.group(1) for m in SEL.finditer(data)]
    snaps = []
    cur = None
    for line in data.splitlines():
        if SIZE.search(line):
            cur = []
            snaps.append(cur)
            continue
        m = ROW.search(line)
        if m and cur is not None:
            cur.append(m.group(2))
    texts = [b"\n".join(s) for s in snaps]
    offs = [v[0] for v in views]
    chk(bool(views), "view lines present (%d)" % len(views))
    chk(any(v[1] >= 30 for v in views), "scrollback holds the marker lines (max %d)" % max([v[1] for v in views] or [0]))
    chk(any(0 < o < 30 for o in offs), "wheel up moved the view into history")
    chk(any(o >= 30 for o in offs), "wheel far up reached deep history (max %d)" % max(offs or [0]))
    first = next((i for i, o in enumerate(offs) if o > 0), None)
    chk(first is not None and 0 in offs[first:], "wheel down / typing snapped back to live view")
    chk(any(b"sbmark-" in t for t in texts), "marker rows are in the grid")
    chk(len(sels) > 0, "mouse drag made an active selection (%d dump lines)" % len(sels))
    refused = max([t.count(b"cannot run") for t in texts] or [0])
    chk(refused >= 5, "Ctrl+Shift+C then Ctrl+Shift+V pasted the selected rows into the shell (%d lines)" % refused)
    alive = [t for t in texts if t.count(b"ALIVE-AFTER-COPY") >= 2]
    chk(bool(alive), "Ctrl+Shift+C without selection leaves the shell alive")
    tabs = []
    for m in TABS.finditer(data):
        st = (int(m.group(1)), int(m.group(2)))
        if not tabs or tabs[-1] != st:
            tabs.append(st)
    chk((2, 1) in tabs and tabs[-1][0] == 1, "second tab opened and closed (%s)" % tabs)
    last = texts[-1] if texts else b""
    chk(b"PID" in last and b"ping" not in last.split(b"PID", 1)[1], "no ping survives its closed tab")
    print("== result ==")
    print("  %d ok, %d fail" % (ok, bad))
    return 1 if bad else 0


sys.exit(main())
