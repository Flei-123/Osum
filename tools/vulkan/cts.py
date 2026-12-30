#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Runs cases of the Vulkan conformance tests (deqp-vk) on a driver, goes on behind a crash and sums up.

    cts.py LIBRARY CASES RESULTS [--jobs N]     CASES: one case name per line; RESULTS: verdict, case and message, separated by tabs

DEQP_VK names the folder with deqp-vk and its data, DEQP_ROOT a root file system with musl and libstdc++, which deqp-vk is linked against.
"""
import argparse
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))  # python3 -I leaves it out
import deqprun  # noqa: E402

DEQP = os.environ.get("DEQP_VK", "/root/jarvis/data/deqpvk/deqp")
ROOT = os.environ.get("DEQP_ROOT", "/root/fxhp/fx-root")
RUNTIME = os.environ.get("DEQP_RUNTIME", "/root/fxhp/mesa-26.1.6/root/usr/lib")


def starter(library):
    def command(work):
        return ["bwrap", "--ro-bind", ROOT, "/", "--dev", "/dev", "--proc", "/proc", "--tmpfs", "/tmp", "--bind", work, "/tmp/work",
                "--ro-bind", DEQP, "/tmp/deqp", "--ro-bind", RUNTIME, "/tmp/runtime", "--ro-bind", library, "/tmp/driver/libvulkan.so.1",
                "--chdir", "/tmp/deqp", "--unshare-pid", "--die-with-parent",
                "--setenv", "LD_LIBRARY_PATH", "/tmp/driver:/tmp/runtime:/usr/lib:/lib", "--setenv", "OSUM_VULKAN", "cpu", "/tmp/deqp/deqp-vk"]
    return command


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("library")
    parser.add_argument("cases")
    parser.add_argument("results")
    parser.add_argument("--jobs", type=int, default=8)
    options = parser.parse_args()
    names = [line.strip() for line in open(options.cases) if line.strip()]
    found = deqprun.run_parallel(starter(os.path.abspath(options.library)), names, options.jobs)
    deqprun.write(options.results, names, found)
    deqprun.summary(names, found, lambda name: name.split(".")[1])


if __name__ == "__main__":
    main()
