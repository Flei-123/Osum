#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Runs the conformance tests of OpenGL and OpenGL ES on our own OpenGL, or over Mesa's Zink on a Vulkan driver.

    gles.py LIBRARY|lavapipe RESULTS [--groups FILE] [--cases FILE] [--jobs N] [--every N] [--against RESULTS] [--strict REASONS]

LIBRARY is our libEGL.so.1, or our libvulkan.so.1 below Zink. --groups: lines "gles3 pattern", by default the groups of tools/mesa. --cases: single cases instead.
--every takes each Nth of them. --strict: exit 1 when a case fails or is missing for a reason that is not one of the lines of the file.
Lines with "khr-gles32 pattern" or "khr-gl33 pattern" are for the suite of Khronos itself, which has other cases.
--against names the cases that failed here and passed there, for example on lavapipe. Needs the root of tools/gpuref/zink.sh.
"""
import argparse
import fnmatch
import os
import pathlib
import subprocess
import sys

HERE = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / "vulkan"))
import deqprun  # noqa: E402

ROOT = pathlib.Path(os.environ.get("GPUREF", "/root/jarvis/data/gpuref")) / "root"
SETTINGS = {"LD_LIBRARY_PATH": "/tmp/driver:/opt/zink/lib", "EGL_PLATFORM": "surfaceless", "GALLIUM_DRIVER": "zink", "LIBGL_ALWAYS_SOFTWARE": "1",
            "MESA_LOADER_DRIVER_OVERRIDE": "zink", "OSUM_VULKAN": "cpu", "HOME": "/tmp", "MESA_LOG_FILE": "", "OSUM_VULKAN_THREADS": "1", "LP_NUM_THREADS": "1"}
SCREEN = {True: "pbuffer", False: "fbo"}  # Zink has no pbuffer without a window system
CONFIG = ["--deqp-gl-config-name=rgba8888d24s8", "--deqp-surface-width=256", "--deqp-surface-height=256"]
# These use the framebuffer object number 1 without asking for it. That is the screen here, so they leave it broken for the rest of the process.
BREAKS_SCREEN = ("dEQP-GLES2.functional.fbo.render.shared_colorbuffer_clear.", "dEQP-GLES2.functional.fbo.render.texsubimage.")
GOOD = ("Pass", "NotSupported", "QualityWarning", "CompatibilityWarning", "Waiver")


def is_direct(library):
    return os.path.basename(library).startswith("libEGL")


def screen(library):
    return [f"--deqp-surface-type={SCREEN[is_direct(library)]}"] + CONFIG


def sandbox(library):
    words = ["bwrap", "--ro-bind", ROOT, "/", "--dev", "/dev", "--proc", "/proc", "--tmpfs", "/tmp", "--unshare-pid", "--die-with-parent"]
    places = ["libEGL.so.1", "libEGL.so", "libGLESv2.so.2", "libGLESv2.so", "libGL.so"] if is_direct(library) else ["libvulkan.so.1"]
    if library != "lavapipe":
        for place in places:
            words += ["--ro-bind", os.path.abspath(library), f"/tmp/driver/{place}"]
    for name, value in SETTINGS.items():
        words += ["--setenv", name, value]
    return words


def program(api):
    """Where to start the suite, and as what."""
    if api.startswith("khr-"):
        return ["--chdir", "/opt/gles/glcts.d", "/opt/gles/glcts.d/glcts"]
    return ["--chdir", "/opt/gles", f"/opt/gles/deqp-{api}"]


def starter(library, api):
    return lambda work: sandbox(library) + ["--bind", work, "/tmp/work"] + program(api) + screen(library)


def api_of(name):
    return name.split(".")[0].removeprefix("dEQP-").lower()


def every_case(api):
    """The names of all cases, kept beside the programs."""
    kept = ROOT / "opt/gles" / f"{api}-cases.txt"
    if not kept.exists():
        words = sandbox("lavapipe") + program(api) + screen("lavapipe") + ["--deqp-runmode=stdout-caselist", "--deqp-log-filename=/tmp/log"]
        if api.startswith("khr-"):  # all packages are in one program
            words += ["-n", api.upper() + ".*"]
        lines = subprocess.run(words, capture_output=True, check=True, text=True).stdout.splitlines()
        kept.write_text("".join(line.removeprefix("TEST: ") + "\n" for line in lines if line.startswith("TEST: ")))
    return kept.read_text().split()


def cases_of(groups):
    names = []
    for line in filter(str.strip, open(groups)):
        api, pattern = line.split()
        names += fnmatch.filter(every_case(api), pattern)
    return list(dict.fromkeys(names))  # groups may overlap, the suite refuses a name given twice


def compare(names, found, path):
    other = dict(line.split("\t")[1::-1] for line in open(path))
    worse = [name for name in names if found[name][0] not in GOOD and other.get(name) == "Pass"]
    missing = [name for name in names if found[name][0] == "NotSupported" and other.get(name) == "Pass"]
    print(f"fail here, pass there: {len(worse)}; not offered here, pass there: {len(missing)}")


def is_wrong(verdict, reasons):
    kind, words = verdict
    return kind not in GOOD or (kind == "NotSupported" and not any(reason in words for reason in reasons))


def judge(names, found, path):
    reasons = [line.strip() for line in open(path) if line.strip()]
    wrong = [name for name in names if is_wrong(found[name], reasons)]
    for name in wrong:
        print("WRONG", name, *found[name])
    return not wrong


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("library")
    parser.add_argument("results")
    parser.add_argument("--groups", default=HERE.parent / "mesa/deqp-groups.txt")
    parser.add_argument("--cases")
    parser.add_argument("--jobs", type=int, default=16)
    parser.add_argument("--every", type=int, default=1)
    parser.add_argument("--against")
    parser.add_argument("--strict")
    options = parser.parse_args()
    names = open(options.cases).read().split() if options.cases else cases_of(options.groups)
    names = names[::options.every]
    found = {}
    for api in sorted({api_of(name) for name in names}):
        own = [name for name in names if api_of(name) == api]
        alone = [name for name in own if name.startswith(BREAKS_SCREEN) and not is_direct(options.library)]
        together = [name for name in own if name not in set(alone)]
        found |= deqprun.run_parallel(starter(options.library, api), together, options.jobs)
        for name in alone:
            found |= deqprun.run_all(starter(options.library, api), [name])
    deqprun.write(options.results, names, found)
    deqprun.summary(names, found, lambda name: ".".join(name.split(".")[:3]))
    if options.against:
        compare(names, found, options.against)
    if options.strict and not (names and judge(names, found, options.strict)):
        sys.exit(1)


if __name__ == "__main__":
    main()
