#!/usr/bin/env python3
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import deqpcheck

COLUMNS = ("started", "pass", "fail", "notsupported", "cut", "crash")


def applicable(group):
    return group["started"] - group["notsupported"]


def rate(group):
    count = applicable(group)
    return "%.1f%%" % (100.0 * group["pass"] / count) if count else "-"


def only_failures(failures, other):
    other_names = {name for _, name in other}
    return [name for _, name in failures if name not in other_names]


def print_table(os_groups, linux_groups):
    print("| group | OS pass/run | Linux pass/run | OS rate | Linux rate |")
    print("|---|---|---|---|---|")
    totals = {"os": dict.fromkeys(deqpcheck.KEYS, 0), "linux": dict.fromkeys(deqpcheck.KEYS, 0)}
    empty = dict.fromkeys(deqpcheck.KEYS, 0)
    for name in sorted(set(os_groups) | set(linux_groups)):
        os_group = os_groups.get(name, empty)
        linux_group = linux_groups.get(name, empty)
        if os_group["started"] and linux_group["started"]:
            for key in deqpcheck.KEYS:
                totals["os"][key] += os_group[key]
                totals["linux"][key] += linux_group[key]
        print("| %s | %d/%d | %d/%d | %s | %s |" % (name, os_group["pass"], applicable(os_group), linux_group["pass"], applicable(linux_group), rate(os_group), rate(linux_group)))
    print("| total (groups run on both) | %d/%d | %d/%d | %s | %s |" % (totals["os"]["pass"], applicable(totals["os"]), totals["linux"]["pass"], applicable(totals["linux"]), rate(totals["os"]), rate(totals["linux"])))


def main():
    os_groups, os_failures = deqpcheck.parse(sys.argv[1])
    linux_groups, linux_failures = deqpcheck.parse(sys.argv[2])
    print_table(os_groups, linux_groups)
    print("failing only on OS: %d" % len(only_failures(os_failures, linux_failures)))
    for name in only_failures(os_failures, linux_failures)[:60]:
        print("  " + name)
    print("failing only on Linux: %d" % len(only_failures(linux_failures, os_failures)))


if __name__ == "__main__":
    main()
