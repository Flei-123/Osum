#!/usr/bin/env python3
import re
import sys

GROUP = re.compile(r"^DEQPG (\S+) rc=(-?\d+) (.*)$")
FAIL = re.compile(r"^DEQPF (\S+) (\S+)")
TIMEOUT_RC = 143
KEYS = ("started", "pass", "fail", "notsupported", "qualitywarning", "compatwarning", "crash", "cut", "internalerror", "timeout", "resourceerror")


def parse(path):
    groups = {}
    failures = []
    with open(path, encoding="utf-8", errors="replace") as handle:
        for line in handle:
            line = line.rstrip("\n")
            match = GROUP.match(line)
            if match:
                values = dict(item.split("=") for item in match.group(3).split())
                groups[match.group(1)] = {key: int(values.get(key, 0) or 0) for key in KEYS}
                groups[match.group(1)]["rc"] = int(match.group(2))
                if groups[match.group(1)]["rc"] == TIMEOUT_RC and groups[match.group(1)]["crash"]:
                    groups[match.group(1)]["cut"] += groups[match.group(1)]["crash"]
                    groups[match.group(1)]["crash"] = 0
                continue
            match = FAIL.match(line)
            if match:
                failures.append((match.group(1), match.group(2)))
    return groups, failures


def load_baseline(path):
    baseline = {}
    with open(path, encoding="utf-8") as handle:
        for line in handle:
            fields = line.split()
            if len(fields) == 2:
                baseline[fields[0]] = int(fields[1])
    return baseline


def main():
    groups, failures = parse(sys.argv[1])
    baseline = load_baseline(sys.argv[2]) if len(sys.argv) > 2 else {}
    totals = {key: sum(group[key] for group in groups.values()) for key in KEYS}
    print("groups=%d" % len(groups))
    for key in KEYS:
        print("%s=%d" % (key, totals[key]))
    applicable = totals["started"] - totals["notsupported"]
    print("pass_rate_milli=%d" % (1000 * totals["pass"] // applicable if applicable else 0))
    regressions = [name for name, floor in baseline.items() if groups.get(name, {}).get("pass", 0) < floor]
    print("regressions=%d" % len(regressions))
    for name in regressions:
        print("regression %s %d < %d" % (name, groups.get(name, {}).get("pass", 0), baseline[name]))
    for name, group in sorted(groups.items()):
        print("group %s pass=%d fail=%d crash=%d notsupported=%d started=%d rc=%d" % (name, group["pass"], group["fail"], group["crash"], group["notsupported"], group["started"], group["rc"]))
    for kind, name in failures[:200]:
        print("failure %s %s" % (kind, name))


if __name__ == "__main__":
    main()
