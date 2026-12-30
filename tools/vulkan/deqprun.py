#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Runs cases of a dEQP program in several processes, goes on behind a crash and sums up. Used by cts.py (Vulkan) and gles.py (OpenGL ES)."""
import collections
import concurrent.futures
import pathlib
import re
import subprocess
import tempfile

SECONDS = 900
MEMORY = "/dev/shm"  # the logs nobody reads would wait for the disk of a busy server
CASE = re.compile(r"Test case '(.*)'\.\.")
VERDICT = re.compile(r"  (\w+)(?: \((.*)\))?")
QUIET = ["--deqp-log-images=disable", "--deqp-log-shader-sources=disable", "--deqp-log-filename=/tmp/work/log", "--deqp-caselist-file=/tmp/work/cases"]


def verdicts(output, end):
    """What the program said about each case it got to. A case without a verdict took the process down."""
    found, current = {}, None
    for line in output.decode(errors="replace").splitlines():
        if case := CASE.match(line):
            current = case.group(1)
        elif current and (verdict := VERDICT.fullmatch(line)):
            found[current] = (verdict.group(1), verdict.group(2) or "")
            current = None
    if current:
        found[current] = ("Crash", end)
    return found


def last_line(words):
    return (words.decode(errors="replace").strip().splitlines() or [""])[-1].replace("\t", " ")


def run(command, work, names):
    """command: function that gets the folder shown to the program as /tmp/work and gives the words to start it."""
    (work / "cases").write_text("\n".join(names) + "\n")
    try:
        done = subprocess.run(command(work) + QUIET, capture_output=True, timeout=SECONDS)
        return verdicts(done.stdout, f"{done.returncode} {last_line(done.stderr)}"), done.stderr
    except subprocess.TimeoutExpired as late:
        return verdicts(late.stdout or b"", "timeout"), late.stderr or b""


def run_all(command, names):
    found = {}
    with tempfile.TemporaryDirectory(dir=MEMORY) as work:
        while left := [name for name in names if name not in found]:
            more, words = run(command, pathlib.Path(work), left)
            if not more:  # it does not even start
                return found | {name: ("Lost", last_line(words) or "the program says nothing") for name in left}
            found |= more
    return found


def run_parallel(command, names, jobs):
    found = {}
    with concurrent.futures.ThreadPoolExecutor(jobs) as pool:
        for part in pool.map(lambda first: run_all(command, names[first::jobs]), range(jobs)):
            found |= part
    return found


def write(path, names, found):
    with open(path, "w") as out:
        out.writelines(f"{found[name][0]}\t{name}\t{found[name][1]}\n" for name in names)


def summary(names, found, group_of):
    totals = collections.defaultdict(collections.Counter)
    for name in names:
        for group in (group_of(name), "ALL"):
            totals[group][found[name][0]] += 1
    for group in sorted(totals):
        print(group, " ".join(f"{verdict}={count}" for verdict, count in sorted(totals[group].items())))
