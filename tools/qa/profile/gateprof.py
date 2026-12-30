#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Run one command and record where its wall time goes (see README.md)."""
import collections
import json
import os
import signal
import subprocess
import sys
import time

TICK = os.sysconf("SC_CLK_TCK")
STEP = 0.5
# below this the whole process tree counts as waiting, not working
IDLE_CORES = 0.25
COMPILERS = ("firnc", "cc1", "clang", "rustc", "ld")


def kind(name):
    if name.startswith(COMPILERS):
        return "compile"
    if name.startswith("qemu"):
        return "vm"
    if name.startswith("python"):
        return "python"
    return "other"


def read(path):
    try:
        with open(path, "rb") as f:
            return f.read().decode(errors="replace")
    except OSError:
        return ""


def tree(root):
    """pid -> (name, cpu ticks) for every descendant of root."""
    children, info = collections.defaultdict(list), {}
    for entry in os.listdir("/proc"):
        if not entry.isdigit():
            continue
        stat = read(f"/proc/{entry}/stat")
        if not stat:
            continue
        fields = stat[stat.rindex(")") + 2:].split()
        children[int(fields[1])].append(int(entry))
        name = stat[stat.index("(") + 1:stat.rindex(")")]
        info[int(entry)] = (name, int(fields[11]) + int(fields[12]))
    found, todo = {}, [root]
    while todo:
        for child in children[todo.pop()]:
            todo.append(child)
            found[child] = info[child]
    return found


def state_of(used, alive, seconds):
    if sum(used.values()) / seconds >= IDLE_CORES:
        return "busy " + max(used, key=used.get)
    return "idle, vm running" if "vm" in alive else "idle, no vm"


def profile(command, log_path, limit):
    with open(log_path, "w") as log:
        child = subprocess.Popen(command, stdout=log, stderr=subprocess.STDOUT,
                                 stdin=subprocess.DEVNULL, start_new_session=True)
    start = last = time.time()
    ticks, processes = {}, {}
    states, cpu = collections.Counter(), collections.Counter()
    while child.poll() is None:
        time.sleep(STEP)
        now = time.time()
        used, alive = collections.Counter(), set()
        for pid, (name, total) in tree(child.pid).items():
            used[kind(name)] += max(0, total - ticks.get(pid, 0)) / TICK
            alive.add(kind(name))
            ticks[pid] = total
            proc = processes.setdefault(pid, {"name": name, "first": now - start, "cpu": 0.0, "cmd": ""})
            proc.update(name=name, last=now - start, cpu=total / TICK)
            proc["cmd"] = read(f"/proc/{pid}/cmdline").replace("\0", " ")[:300] or proc["cmd"]
        cpu.update(used)
        states[state_of(used, alive, now - last)] += now - last
        last = now
        if limit and now - start > limit:
            os.killpg(child.pid, signal.SIGTERM)
            child.wait()
    return {"rc": child.returncode, "total": round(time.time() - start, 1),
            "load": os.getloadavg()[0],
            "states": {k: round(v, 1) for k, v in states.most_common()},
            "cpu": {k: round(v, 1) for k, v in cpu.items()},
            "processes": sorted(processes.values(), key=lambda p: p["first"])}


def main(argv):
    if len(argv) < 3:
        sys.exit("usage: gateprof.py <out-prefix> <limit-seconds|0> <command...>")
    out, limit, command = argv[0], int(argv[1]), argv[2:]
    result = profile(command, out + ".log", limit)
    with open(out + ".json", "w") as f:
        json.dump(result, f)
    print(json.dumps({k: v for k, v in result.items() if k != "processes"}))


if __name__ == "__main__":
    main(sys.argv[1:])
