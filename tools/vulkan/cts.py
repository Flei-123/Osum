#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Runs cases of the Vulkan conformance tests (deqp-vk) on a driver, goes on behind a crash and sums up.

    cts.py LIBRARY CASES RESULTS [--jobs N]     CASES: one case name per line; RESULTS: verdict, case and message, separated by tabs

DEQP_VK names the folder with deqp-vk and its data, DEQP_ROOT a root file system with musl and libstdc++, which deqp-vk is linked against.
"""
import argparse
import collections
import concurrent.futures
import os
import pathlib
import re
import subprocess
import tempfile

DEQP = os.environ.get("DEQP_VK", "/root/jarvis/data/deqpvk/deqp")
ROOT = os.environ.get("DEQP_ROOT", "/root/fxhp/fx-root")
RUNTIME = os.environ.get("DEQP_RUNTIME", "/root/fxhp/mesa-26.1.6/root/usr/lib")
SECONDS = 900
CASE = re.compile(r"Test case '(.*)'\.\.")
VERDICT = re.compile(r"  (\w+)(?: \((.*)\))?")


def run(library, work, names):
    """Starts deqp-vk once; returns what it said about each case it got to. A case without a verdict took the process down."""
    (work / "cases").write_text("\n".join(names) + "\n")
    command = ["bwrap", "--ro-bind", ROOT, "/", "--dev", "/dev", "--proc", "/proc", "--tmpfs", "/tmp", "--bind", work, "/tmp/work",
               "--ro-bind", DEQP, "/tmp/deqp", "--ro-bind", RUNTIME, "/tmp/runtime", "--ro-bind", library, "/tmp/driver/libvulkan.so.1",
               "--chdir", "/tmp/deqp", "--unshare-pid", "--die-with-parent",
               "--setenv", "LD_LIBRARY_PATH", "/tmp/driver:/tmp/runtime:/usr/lib:/lib", "--setenv", "OSUM_VULKAN", "cpu",
               "/tmp/deqp/deqp-vk", "--deqp-log-images=disable", "--deqp-log-shader-sources=disable", "--deqp-log-filename=/tmp/work/log",
               "--deqp-caselist-file=/tmp/work/cases"]
    try:
        done = subprocess.run(command, capture_output=True, timeout=SECONDS)
        output, end = done.stdout, str(done.returncode)
    except subprocess.TimeoutExpired as late:
        output, end = late.stdout or b"", "timeout"
    found, current = {}, None
    for line in output.decode("latin1").split("\n"):
        if case := CASE.match(line):
            current = case.group(1)
        elif current and (verdict := VERDICT.match(line)):
            found[current] = (verdict.group(1), verdict.group(2) or "")
            current = None
    if current:
        found[current] = ("Crash", end)
    return found


def run_all(library, names):
    found = {}
    with tempfile.TemporaryDirectory() as work:
        while left := [name for name in names if name not in found]:
            more = run(library, pathlib.Path(work), left)
            if not more:  # it does not even start
                return found | {name: ("Lost", "deqp-vk says nothing") for name in left}
            found |= more
    return found


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("library")
    parser.add_argument("cases")
    parser.add_argument("results")
    parser.add_argument("--jobs", type=int, default=8)
    options = parser.parse_args()
    names = [line.strip() for line in open(options.cases) if line.strip()]
    library = os.path.abspath(options.library)
    found = {}
    with concurrent.futures.ThreadPoolExecutor(options.jobs) as pool:
        for part in pool.map(lambda first: run_all(library, names[first::options.jobs]), range(options.jobs)):
            found |= part
    with open(options.results, "w") as out:
        out.writelines(f"{found[name][0]}\t{name}\t{found[name][1]}\n" for name in names)
    totals = collections.defaultdict(collections.Counter)
    for name in names:
        for group in (name.split(".")[1], "ALL"):
            totals[group][found[name][0]] += 1
    for group in sorted(totals):
        print(group, " ".join(f"{verdict}={count}" for verdict, count in sorted(totals[group].items())))


if __name__ == "__main__":
    main()
