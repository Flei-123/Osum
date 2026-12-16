#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Static check of the /proc node id ranges (kernel/fs/procfs/pfnode.fi + pfreg.fi).

pfnode dispatches hand-coded global ids (G_*) before the name registry of pfreg (TOP_FIRST..),
so an overlap makes one file silently answer with another (r1343: /proc/cmdline returned /proc/sleep).

usage: check.py [pfnode.fi pfreg.fi]   exit 0 = consistent, 1 = problems (printed one per line)
"""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
PFNODE = ROOT / "kernel/fs/procfs/pfnode.fi"
PFREG = ROOT / "kernel/fs/procfs/pfreg.fi"
CONST = re.compile(r"^const ([A-Z0-9_]+): u64 = (\d+)\s*$", re.M)
# Range markers share the G_/F_ prefix but are not node ids.
NOT_IDS = {"G_LAST", "G_END", "F_LAST", "F_END"}


def consts(text):
    return {name: int(value) for name, value in CONST.findall(text)}


def table_names(text, table):
    match = re.search(r'static mut %s: \[u8; (\d+)\] = b"([^"]*)"' % table, text)
    if not match:
        return None, None
    raw = match.group(2).replace("\\x0a", "\n")
    return int(match.group(1)), raw


def check_ids(prefix, values, problems):
    ids = {n: v for n, v in values.items() if n.startswith(prefix) and n not in NOT_IDS}
    seen = {}
    for name, value in sorted(ids.items(), key=lambda kv: kv[1]):
        if value in seen:
            problems.append(f"{name} = {value} collides with {seen[value]}")
        seen[value] = name
    return ids


def check_table(text, table, count_name, reg, problems):
    length, raw = table_names(text, table)
    if raw is None:
        problems.append(f"{table} not found")
        return []
    entries = raw.split("\n")[:-1]
    # b"..." literals carry no trailing NUL: the array length is exactly the byte count.
    if length != len(raw):
        problems.append(f"{table}: array length {length}, expected {len(raw)}")
    if len(entries) != reg.get(count_name):
        problems.append(f"{count_name} = {reg.get(count_name)}, {table} has {len(entries)} names")
    dups = sorted({e for e in entries if entries.count(e) > 1})
    if dups:
        problems.append(f"{table}: duplicate names {', '.join(dups)}")
    return entries


def check_global_range(node, reg, problems):
    globals_ = check_ids("G_", node, problems)
    if globals_ and max(globals_.values()) != node.get("G_LAST"):
        problems.append(f"G_LAST = {node.get('G_LAST')}, highest G_ id is {max(globals_.values())}")
    if reg.get("TOP_FIRST") != node.get("G_LAST", -1) + 1:
        problems.append(f"TOP_FIRST = {reg.get('TOP_FIRST')} must be G_LAST + 1 = {node.get('G_LAST', -1) + 1}")


def check_pid_range(node, reg, pid_names, problems):
    files = check_ids("F_", node, problems)
    if reg.get("PID_FIRST") != node.get("F_LAST", -1) + 1:
        problems.append(f"PID_FIRST = {reg.get('PID_FIRST')} must be F_LAST + 1 = {node.get('F_LAST', -1) + 1}")
    pid_end = reg.get("PID_FIRST", 0) + reg.get("PID_COUNT", 0)
    late = [v for v in files.values() if v > node.get("F_LAST", 0)]
    if late and min(late) != pid_end:
        problems.append(f"F_ ids above F_LAST start at {min(late)}, PID registry ends at {pid_end - 1}")
    if "smaps" in pid_names and reg.get("SMAPS_SUB") != reg.get("PID_FIRST", 0) + pid_names.index("smaps"):
        problems.append(f"SMAPS_SUB = {reg.get('SMAPS_SUB')} is not the id of 'smaps'")


def check(node_text, reg_text):
    problems = []
    node = consts(node_text)
    reg = consts(reg_text)
    check_table(reg_text, "top_names", "TOP_COUNT", reg, problems)
    pid_names = check_table(reg_text, "pid_names", "PID_COUNT", reg, problems)
    check_global_range(node, reg, problems)
    check_pid_range(node, reg, pid_names, problems)
    return problems


def main(argv):
    node_path, reg_path = (Path(argv[1]), Path(argv[2])) if len(argv) == 3 else (PFNODE, PFREG)
    problems = check(node_path.read_text(encoding="latin-1"), reg_path.read_text(encoding="latin-1"))
    for line in problems:
        print(line)
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
