#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""GPU boot-trial helper for the Surface (Gen12, default) and the HP (Gen9) (docs/INTEL-GPU.md sections 16, 19.2 to 19.9).

  Every command may start with `--device surface|hp` (default surface): the bridge id, the ESP disk and the stage list follow it.

  gpu_trial.py run [--stages a,b] [--out DIR] [--window S] [--min-build N] [--skip-apply] [--dry-run]
                               the whole trial in one call: feed, then stage after stage (words, reboot, read, measure),
                               rollback on any failure; run it under setsid (it takes 30 to 60 minutes)
  gpu_trial.py apply LOGFILE   start `ota system apply bg` and poll until the update is staged (run it under setsid)
  gpu_trial.py words add W...  append boot words to the cmdline of the default ESP entry (saves osboot.bak first)
  gpu_trial.py words remove W...  drop boot words from the cmdline of the default ESP entry (saves osboot.bak first)
  gpu_trial.py words clean     remove the GPU trial words again
  gpu_trial.py read            print the GPU fields; every reply stays below 2 KB (the bridge stalls above that)
  gpu_trial.py reboot
  gpu_trial.py wait SECONDS    after a reboot: wait until the device answers /proc/version again and print it
  gpu_trial.py selftest        offline check of the cmdline editor and of the whole run against an in-memory Surface

The device lock (surface-device.owner, hp-device.owner) is taken by `run` itself. Never grep /proc/gpu over the bridge.
"""
import argparse
import os
import sys
import tempfile

import trial_device
import trial_devices
import trial_esp
import trial_run
from bridge import Bridge

TRIAL_WORDS = ("intelgpublit", "intelgpuddb", "intelgpucoh", "intelgpucomp", "intelgpucompwb", "intelgpurcs", "intelgpudc", "intelgpupsr", "intelgpupsron", "intelgpuvbl", "pmcltrign", "pkgnodemote")
READ_PATTERNS = ("blit_", "hang_", "ppgtt_status", "ppgtt_bad", "flip_status", "fallback_reason", "hw_cursor", "cursor_status", "cursor_alloc",
                 "coh_", "comp_", "rcs_", "back_alias", "default=", "dmc", "dc_state", "dc5_count", "dc6_count", "pw_off", "pw_ctl", "psr_", "vbl_")


def read_fields(bridge):
    for pattern in READ_PATTERNS:
        print(trial_esp.device_text(bridge, "/bin/grep %s /proc/intelgpu" % pattern))


def split_device(argv):
    """`--device KEY` may lead the arguments of every command; the Surface is the default."""
    if argv[:1] != ["--device"]:
        return trial_devices.SURFACE, argv
    if len(argv) < 2 or argv[1] not in trial_devices.DEVICES:
        raise SystemExit("--device needs one of: %s" % ", ".join(trial_devices.DEVICES))
    return trial_devices.DEVICES[argv[1]], argv[2:]


def parse_run(argv, device):
    parser = argparse.ArgumentParser(prog="gpu_trial.py run")
    parser.add_argument("--stages", default=",".join(device.stage_order))
    parser.add_argument("--out", default="")
    parser.add_argument("--window", type=int, default=trial_run.DEFAULT_WINDOW_SECONDS)
    parser.add_argument("--min-build", type=int, default=trial_run.DEFAULT_MIN_BUILD)
    parser.add_argument("--skip-apply", action="store_true")
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args(argv)
    stages = tuple(s for s in args.stages.split(",") if s)
    unknown = [s for s in stages if s not in device.stage_table]
    if unknown:
        parser.error("unknown stage(s) for %s: %s (known: %s)" % (device.key, ", ".join(unknown), ", ".join(device.stage_table)))
    return args, stages


def plan_text(stages, device):
    return "\n".join("stage %-8s words [%s] %s" % (n, " ".join(device.stage_table[n].words), device.stage_table[n].note) for n in stages)


def run_command(argv, device):
    args, stages = parse_run(argv, device)
    print(plan_text(stages, device))
    if args.dry_run:
        return 0
    out = args.out or tempfile.mkdtemp(prefix="gpu-trial-")
    print("results in " + out)
    bridge = Bridge(device=device.bridge_id)
    if not bridge.online():
        raise SystemExit("device %s is offline" % device.bridge_id)
    ctx = trial_run.TrialContext(bridge=bridge, device=device, stages=stages, out_dir=out, window_seconds=args.window, min_build=args.min_build,
                                 skip_apply=args.skip_apply, owner="gpu_trial.py run pid %d" % os.getpid())
    return trial_run.run_trial(ctx)


def main(argv):
    device, argv = split_device(argv)
    if argv[:1] == ["selftest"]:
        import trial_selftest
        return trial_selftest.selftest()
    if argv[:1] == ["run"]:
        return run_command(argv[1:], device)
    bridge = Bridge(device=device.bridge_id)
    if argv[:1] == ["wait"] and len(argv) == 2:
        print(trial_device.wait_for_device(bridge, int(argv[1])))
        return 0
    if not bridge.online():
        raise SystemExit("device %s is offline" % device.bridge_id)
    if argv[:2] == ["words", "add"]:
        trial_esp.change_words(bridge, device, argv[2:], ())
    elif argv[:2] == ["words", "remove"]:
        trial_esp.change_words(bridge, device, (), argv[2:])
    elif argv[:2] == ["words", "clean"]:
        trial_esp.change_words(bridge, device, (), TRIAL_WORDS)
    elif argv[:1] == ["apply"] and len(argv) == 2:
        with open(argv[1], "a", buffering=1) as log:
            trial_device.apply_update(bridge, lambda line: log.write(line + "\n"))
    elif argv[:1] == ["read"]:
        read_fields(bridge)
    elif argv[:1] == ["reboot"]:
        print(trial_device.reboot(bridge))
    else:
        raise SystemExit(__doc__)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
