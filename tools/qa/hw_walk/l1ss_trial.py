#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""One-command trial of the PCIe L1 PM Substates (default on, opt-out word `nopcil1ss`) (kernel/bus/pcil1ss.fi) on the Surface Laptop 4.

  l1ss_trial.py [--device surface|hp] run [--min-build N] [--window S] [--keep]
  l1ss_trial.py selftest

Steps: word `nopcil1ss` on the ESP, reboot, idle baseline (pkg_mw of /proc/thermal, pkg_c* of /proc/cpus, NVMe hashes), word
removed, reboot, `l1ss` lines of /proc/pcie, NVMe copy + hash loop, klog scan for AER / timeouts, the same idle window again.
The word is always removed at the end; the device is rebooted unless --keep.
Run it under setsid (about 12 minutes). Needs the device lock like gpu_trial.py.
"""
import os
import sys
import time

import trial_device
import trial_devices
import trial_esp
import trial_run
from bridge import Bridge

WORD = "nopcil1ss"  # opt-out word: the baseline runs with it, the trial without
MIN_BUILD = 8965
DEFAULT_WINDOW_SECONDS = 120
SAMPLE_SECONDS = 10
IO_ROUNDS = 5
IO_SOURCE = "/lib/sans.ttf"
IO_COPY = "/tmp/l1ss.copy"
HASH_FILES = ("/bin/sh", "/lib/mono.ttf", IO_SOURCE)
KLOG_PATTERNS = ("AER", "aer:", "timeout", "NVMe")


def parse_tokens(text):
    """key=value tokens of every line as a dict of ints (strings stay strings)."""
    out = {}
    for token in text.split():
        if "=" in token:
            key, value = token.split("=", 1)
            out[key] = int(value) if value.lstrip("-").isdigit() else value
    return out


def read_power(bridge):
    thermal = parse_tokens(trial_esp.device_text(bridge, "/bin/grep pkg_mw /proc/thermal"))
    cpus = parse_tokens(trial_esp.device_text(bridge, "/bin/grep pkg_c /proc/cpus"))
    return {"pkg_mw": thermal.get("pkg_mw"), **{k: v for k, v in cpus.items() if k.startswith("pkg_c")}}


def idle_window(bridge, seconds):
    """Mean pkg_mw over `seconds` and the growth of every pkg_c counter."""
    first = read_power(bridge)
    samples = []
    end = time.time() + seconds
    while time.time() < end:
        time.sleep(SAMPLE_SECONDS)
        reading = read_power(bridge)
        if isinstance(reading["pkg_mw"], int):
            samples.append(reading["pkg_mw"])
    last = read_power(bridge)
    counters = {k: last[k] - first[k] for k in first if k.startswith("pkg_c") and isinstance(last.get(k), int) and isinstance(first[k], int)}
    return {"pkg_mw_mean": sum(samples) / len(samples) if samples else None, "samples": len(samples), "counter_growth": counters}


def hashes(bridge):
    """Output of `shasum` per file: the files are read from the NVMe, so a changed hash means a wrong read."""
    return {path: trial_esp.device_text(bridge, "/bin/shasum " + path).strip() for path in HASH_FILES}


def io_loop(bridge):
    """Copy + hash rounds through the NVMe; returns the list of failure texts."""
    failures = []
    reference = trial_esp.device_text(bridge, "/bin/shasum " + IO_SOURCE).split()[:1]
    for round_no in range(IO_ROUNDS):
        trial_esp.device_text(bridge, "/bin/cp %s %s" % (IO_SOURCE, IO_COPY))
        copy = trial_esp.device_text(bridge, "/bin/shasum " + IO_COPY).split()[:1]
        if not reference or copy != reference:
            failures.append("round %d: copy hash %s != %s" % (round_no, copy, reference))
    trial_esp.device_text(bridge, "/bin/rm " + IO_COPY)
    return failures


def klog_hits(bridge):
    hits = {}
    for pattern in KLOG_PATTERNS:
        text = trial_esp.device_text(bridge, "/bin/grep %s /var/log/klog" % pattern).strip()
        hits[pattern] = len(text.splitlines()) if text and not text.startswith("(exit") else 0
    return hits


def judge_l1ss(pcie_text):
    """(name, ok, detail) rows for the l1ss lines of /proc/pcie."""
    head = parse_tokens(pcie_text.splitlines()[0]) if pcie_text.strip() else {}
    links = [parse_tokens(line) for line in pcie_text.splitlines() if line.startswith("l1ss link")]
    rows = [("opt-out word absent", head.get("off") == 0, "off=%s" % head.get("off")),
            ("a link programmed", head.get("l1ss", 0) >= 1, "l1ss=%s" % head.get("l1ss"))]
    for link in links:
        rows.append(("link read-back ok", link.get("stat") == 1, "stat=%s en=%s ctl1=%s ctl2=%s thr_us=%s" % tuple(link.get(k) for k in ("stat", "en", "ctl1", "ctl2", "thr_us"))))
    return rows


def reboot_and_wait(bridge):
    trial_device.reboot(bridge)
    print(trial_device.wait_for_device(bridge, trial_device.DEFAULT_WAIT_SECONDS).replace("\n", " | ")[:200])


def run_trial(bridge, device, window):
    trial_esp.change_words(bridge, device, (WORD,), ())
    reboot_and_wait(bridge)
    before = {"power": idle_window(bridge, window), "hashes": hashes(bridge)}
    print("baseline with %s:" % WORD, before["power"])
    trial_esp.change_words(bridge, device, (), (WORD,))
    reboot_and_wait(bridge)
    pcie = trial_esp.device_text(bridge, "/bin/grep l1ss /proc/pcie")
    print(pcie)
    ok = True
    for name, passed, detail in judge_l1ss(pcie):
        ok = ok and passed
        print("  %-5s %s (%s)" % ("OK" if passed else "FAIL", name, detail))
    nvme = parse_tokens(trial_esp.device_text(bridge, "/bin/grep ready /proc/nvme"))
    failures = io_loop(bridge)
    same = hashes(bridge) == before["hashes"]
    print("  %-5s NVMe ready=%s, %d copy failures, hashes unchanged %s" % ("OK" if nvme.get("ready") == 1 and not failures and same else "FAIL", nvme.get("ready"), len(failures), same))
    ok = ok and nvme.get("ready") == 1 and not failures and same
    print("klog hits:", klog_hits(bridge))
    after = idle_window(bridge, window)
    print("substates on:", after)
    return ok


def run(argv, device):
    min_build = int(argv[argv.index("--min-build") + 1]) if "--min-build" in argv else MIN_BUILD
    window = int(argv[argv.index("--window") + 1]) if "--window" in argv else DEFAULT_WINDOW_SECONDS
    bridge = Bridge(device=device.bridge_id)
    if not bridge.online():
        raise SystemExit("device %s is offline" % device.bridge_id)
    if trial_device.build_of(trial_esp.device_text(bridge, "/bin/ota system status")) < min_build:
        raise SystemExit("build below %d: apply the feed first (gpu_trial.py apply LOG)" % min_build)
    owner = "l1ss_trial.py pid %d" % os.getpid()
    trial_run.acquire_lock(device.lock_file, owner)
    ok = False
    try:
        ok = run_trial(bridge, device, window)
    finally:
        trial_esp.change_words(bridge, device, (), (WORD,))
        if "--keep" not in argv:
            trial_device.reboot(bridge)
        trial_run.release_lock(device.lock_file, owner)
    print("RESULT:", "PASS" if ok else "FAIL")
    return 0 if ok else 1


def selftest():
    good = "l1ss=1 off=0\nl1ss link 00:06.0 stat=1 en=f ctl1=00a01f0f ctl2=00000140 thr_us=86\n"
    assert all(passed for _, passed, _ in judge_l1ss(good))
    assert not all(passed for _, passed, _ in judge_l1ss(good.replace("stat=1", "stat=4")))
    assert not all(passed for _, passed, _ in judge_l1ss("l1ss=0 off=1\n"))
    assert parse_tokens("cpu temp_c=40.0 pkg_mw=2463 core_mw=1")["pkg_mw"] == 2463
    print("l1ss_trial selftest ok")
    return 0


def main(argv):
    device = trial_devices.DEVICES["surface"]
    if argv[:1] == ["--device"] and len(argv) > 2:
        device, argv = trial_devices.DEVICES[argv[1]], argv[2:]
    if argv[:1] == ["selftest"]:
        return selftest()
    if argv[:1] == ["run"]:
        return run(argv[1:], device)
    raise SystemExit(__doc__)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
