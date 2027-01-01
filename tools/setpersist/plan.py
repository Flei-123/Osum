#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Guest scripts and verdict for the settings persistence gate.

  plan.py set   <schema>            guest script: set every key to a non-default value
  plan.py get   <schema>            guest script: read every key back
  plan.py check <schema> <set-out> <get-out>   verdict lines (OK/FAIL), exit 1 on a failure

Keys under /run are skipped: they are runtime state by design.
"""
import re
import sys

# Keys a script guest cannot change, with the reason (anything else must persist).
GUEST_SKIP = {
    "net.dhcp": "needs a live IP address to pin (netd)",
    "wallpaper.image": "needs a picture file (gate tools/settingslive)",
}
STRING_VALUE = {"remote.fixedpw": "gatepass1234"}
# Secrets read back empty over the bus by design: check the file instead.
WRITE_ONLY_FILE = {"remote.fixedpw": "/etc/xremote.secret", "backup.password": "/etc/backup.conf"}


def parse(path):
    keys, cur = [], None
    for line in open(path, encoding="utf-8"):
        m = re.match(r'setting (\S+) (\S+) (\S+) (\S+) ', line)
        if m:
            cur = {"key": m.group(1), "type": m.group(2), "range": m.group(3),
                   "risk": m.group(4), "default": "", "store": ""}
            keys.append(cur)
        elif cur and line.strip().startswith("default"):
            cur["default"] = line.strip()[7:].strip()
        elif cur and line.strip().startswith("store"):
            cur["store"] = line.split()[1]
    return [k for k in keys if not k["store"].startswith("/run/")]


def other_value(k):
    """A value that is valid for the key and differs from its default."""
    t, r, d = k["type"], k["range"], k["default"]
    if k["key"] in STRING_VALUE:
        return STRING_VALUE[k["key"]]
    if t == "bool":
        return "false" if d == "true" else "true"
    if t == "int":
        lo, hi = (int(x) for x in r.split(".."))
        return str(hi if str(hi) != d else lo)
    if t == "enum":
        words = r.split(",")
        return [w for w in words if w != d][-1]
    return ("x" + k["key"].replace(".", ""))[:min(20, int(r))]


def guest_set(keys):
    out = []
    for k in keys:
        if k["key"] in GUEST_SKIP:
            continue
        out.append("echo ==K==%s" % k["key"])
        out.append("act call settings.set key=%s value=%s" % (k["key"], other_value(k)))
        if k["risk"] == "critical":
            out.append("act confirm last")
    return out


def guest_get(keys):
    out = []
    for k in keys:
        if k["key"] in GUEST_SKIP:
            continue
        out.append("echo ==K==%s" % k["key"])
        out.append("act call settings.get key=%s" % k["key"])
        if k["key"] in WRITE_ONLY_FILE:
            out.append("cat %s" % WRITE_ONLY_FILE[k["key"]])
    return out


def sections(path):
    res, cur = {}, None
    for line in open(path, encoding="latin-1"):
        line = line.rstrip("\r\n")
        m = re.match(r"==K==(\S+)", line)
        if m:
            cur = res.setdefault(m.group(1), [])
        elif cur is not None:
            cur.append(line)
    return res


def check(keys, set_out, get_out):
    sets, gets, bad = sections(set_out), sections(get_out), 0
    for k in keys:
        key = k["key"]
        if key in GUEST_SKIP:
            print("  SKIP  %s -- %s" % (key, GUEST_SKIP[key]))
            continue
        want = other_value(k)
        accepted = any(l.startswith("change=") or l.startswith("unchanged=") for l in sets.get(key, []))
        got = [l[6:] for l in gets.get(key, []) if l.startswith("value=")]
        if key in WRITE_ONLY_FILE:
            got = [want] if any(l.endswith("=" + want) for l in gets.get(key, [])) else got
        if not accepted:
            print("  FAIL  %s: set was not accepted: %s" % (key, " | ".join(sets.get(key, [])[:3])))
            bad += 1
        elif got != [want]:
            print("  FAIL  %s: after the reboot %r, wanted %r" % (key, got, want))
            bad += 1
        else:
            print("  OK    %s survives the reboot (%s)" % (key, want))
    print("PERSIST-COUNT %d %d" % (len([k for k in keys if k["key"] not in GUEST_SKIP]), bad))
    return bad


if __name__ == "__main__":
    mode, schema = sys.argv[1], sys.argv[2]
    ks = parse(schema)
    if mode == "set":
        print("\n".join(guest_set(ks)))
    elif mode == "get":
        print("\n".join(guest_get(ks)))
    else:
        sys.exit(1 if check(ks, sys.argv[3], sys.argv[4]) else 0)
