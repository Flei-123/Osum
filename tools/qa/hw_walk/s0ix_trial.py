#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""One-command suspend-to-idle (Modern Standby, S0ix) trial for a device with LPS0 (Surface Laptop 4 by default).

  s0ix_trial.py [--device surface|hp] run [--min-build N] [--stages cap,hold]
  s0ix_trial.py selftest

Every stage sets its boot words on the ESP, reboots, then starts `standby --rtc N` (the RTC alarm brings the device
back by itself; the 30 s safety cap and the 2 Hz tick end a missed wake as well, the TCO watchdog resets a hung
sleep), waits for the bridge and judges /proc/sleep (`prev_phase` names the step a hung sleep died in). The words are removed and the device is rebooted at the end, also after a failure.
  cap : `s2idleon`, RTC 20 s    -> LPS0 calls, D3 in/out, wake by RTC, PC10 counter
  hold: `s2idleon s2hold`, RTC 300 s -> no cap, standby power from the battery energy drop (mWh, coarse)
Run it under setsid. Needs the surface-device.owner lock like gpu_trial.py. If the screen stays black, wait 3 minutes
(watchdog reset); after that hold the power button 10 s and press it again. Only start it with somebody at the device.
"""
import os
import sys
import time

import trial_device
import trial_devices
import trial_esp
import trial_run
from bridge import Bridge

SLEEP_WORDS = ("s2idleon", "s2hold", "nos2idle", "s2poll")
STAGES = {"cap": (("s2idleon",), 20), "hold": (("s2idleon", "s2hold"), 300)}
DEFAULT_STAGES = ("cap", "hold")
WAKE_CAUSE_RTC = 4
SLACK_SECS = 180
POLL_SECS = 5
MIN_BUILD = 8855
MS_PER_S = 1000
SECS_PER_HOUR = 3600
SLEEP_KEYS = ("attempts", "cycles", "cause", "duration_ms", "d3_in", "d3_back", "lps0_calls", "lps0_fail", "pc6_tsc", "pc10_tsc",
              "pkg_msr_ok", "s2idleon", "s2hold", "mode", "lid", "prev_phase")


def as_value(text):
    return int(text) if text.lstrip("-").isdigit() else text


def parse_kv(text):
    """`key value` lines (/proc/sleep) and `key=value` tokens (/proc/battery) as a dict of ints or strings."""
    out = {}
    for line in text.splitlines():
        parts = line.split()
        if len(parts) == 2 and "=" not in line:
            out[parts[0]] = as_value(parts[1])
        for token in parts:
            if "=" in token:
                key, value = token.split("=", 1)
                out[key] = as_value(value)
    return out


def read_state(bridge):
    sleep = parse_kv(trial_esp.device_text(bridge, "/bin/cat /proc/sleep"))
    battery = parse_kv(trial_esp.device_text(bridge, "/bin/cat /proc/battery"))
    return {k: sleep.get(k) for k in SLEEP_KEYS}, battery


def judge(stage, before, after, rtc_secs):
    """List of (name, ok, detail); the last entries are information only (ok None)."""
    rows = [("no sleep died before", not after.get("prev_phase"), "prev_phase %s" % after.get("prev_phase")),
            ("mode is s2idle", after["mode"] == "s2idle", after["mode"]),
            ("one more cycle", after["cycles"] == before["cycles"] + 1, "%s -> %s" % (before["cycles"], after["cycles"])),
            ("woken by the RTC", after["cause"] == WAKE_CAUSE_RTC, "cause %s" % after["cause"]),
            ("LPS0 called without failures", after["lps0_calls"] > before["lps0_calls"] and after["lps0_fail"] == 0,
             "calls %s fail %s" % (after["lps0_calls"], after["lps0_fail"])),
            ("devices back from D3", after["d3_in"] > 0 and after["d3_back"] == after["d3_in"], "in %s back %s" % (after["d3_in"], after["d3_back"])),
            ("slept about %d s" % rtc_secs, rtc_secs * MS_PER_S * 0.8 <= after["duration_ms"] <= (rtc_secs + SLACK_SECS) * MS_PER_S,
             "%s ms" % after["duration_ms"])]
    reached = after["pc10_tsc"] > 0
    rows.append(("PC10 counted (S0ix package state)", None, "pc10_tsc %s pc6_tsc %s" % (after["pc10_tsc"], after["pc6_tsc"])))
    if not reached:
        rows.append(("no PC10: some device or the GPU keeps the package out of it", None, ""))
    return rows


def standby_power_mw(before_battery, after_battery, duration_ms):
    """Mean power over the sleep from the energy drop (`rem`, mWh); None when it cannot be told (charging, no time)."""
    if before_battery.get("state") != after_battery.get("state") or duration_ms <= 0 or "rem" not in before_battery or "rem" not in after_battery:
        return None
    return (before_battery["rem"] - after_battery["rem"]) * SECS_PER_HOUR * MS_PER_S / duration_ms


def wait_back(bridge, limit_secs):
    time.sleep(POLL_SECS)
    start = time.time()
    while time.time() - start < limit_secs:
        if bridge.online() and "build" in trial_esp.device_text(bridge, "/bin/cat /proc/version"):
            return True
        time.sleep(POLL_SECS)
    return False


def run_stage(bridge, device, name):
    words, rtc_secs = STAGES[name]
    trial_esp.change_words(bridge, device, words, SLEEP_WORDS)
    trial_device.reboot(bridge)
    print(trial_device.wait_for_device(bridge, trial_device.DEFAULT_WAIT_SECONDS).replace("\n", " | ")[:200])
    before, battery_before = read_state(bridge)
    print("stage %s before: %s battery %s" % (name, before, battery_before))
    trial_esp.device_text(bridge, '/bin/sh -c "/bin/standby --rtc %d &"' % rtc_secs)
    if not wait_back(bridge, rtc_secs + SLACK_SECS):
        print("FAIL: the device did not come back; press the power button")
        return False
    after, battery_after = read_state(bridge)
    ok = True
    for text, passed, detail in judge(name, before, after, rtc_secs):
        ok = ok and passed is not False
        print("  %-5s %s (%s)" % ({True: "OK", False: "FAIL", None: "info"}[passed], text, detail))
    print("  standby power: %s mW (battery rem %s -> %s mWh)" % (standby_power_mw(battery_before, battery_after, after["duration_ms"]),
                                                                  battery_before.get("rem"), battery_after.get("rem")))
    return ok


def run(argv, device):
    stages = tuple(argv[argv.index("--stages") + 1].split(",")) if "--stages" in argv else DEFAULT_STAGES
    min_build = int(argv[argv.index("--min-build") + 1]) if "--min-build" in argv else MIN_BUILD
    bridge = Bridge(device=device.bridge_id)
    if not bridge.online():
        raise SystemExit("device %s is offline" % device.bridge_id)
    version = trial_esp.device_text(bridge, "/bin/cat /proc/version")
    if trial_device.build_of(version) < min_build:
        raise SystemExit("build below %d: apply the feed first (gpu_trial.py apply LOG)" % min_build)
    trial_run.acquire_lock(device.lock_file, "s0ix_trial.py pid %d" % os.getpid())
    ok = True
    try:
        for name in stages:
            ok = run_stage(bridge, device, name) and ok
    finally:
        trial_esp.change_words(bridge, device, (), SLEEP_WORDS)
        trial_device.reboot(bridge)
        trial_run.release_lock(device.lock_file, "s0ix_trial.py pid %d" % os.getpid())
    return 0 if ok else 1


def selftest():
    before = {"cycles": 0, "lps0_calls": 0}
    good = {"mode": "s2idle", "cycles": 1, "cause": WAKE_CAUSE_RTC, "lps0_calls": 4, "lps0_fail": 0, "d3_in": 5, "d3_back": 5,
            "duration_ms": 20100, "pc10_tsc": 7, "pc6_tsc": 9}
    assert all(passed is not False for _, passed, _ in judge("cap", before, good, 20))
    assert any(passed is False for _, passed, _ in judge("cap", before, dict(good, d3_back=4), 20))
    assert any(passed is False for _, passed, _ in judge("cap", before, dict(good, mode="screen_off"), 20))
    assert parse_kv("mode s2idle\nattempts 3\n")["attempts"] == 3
    assert parse_kv("present=1 rem=4055 state=0")["rem"] == 4055
    assert standby_power_mw({"rem": 100, "state": 1}, {"rem": 99, "state": 1}, 3600000) == 1
    assert standby_power_mw({"rem": 100, "state": 1}, {"rem": 99, "state": 0}, 3600000) is None
    print("s0ix_trial selftest ok")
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
