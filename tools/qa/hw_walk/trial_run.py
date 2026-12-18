# SPDX-License-Identifier: GPL-2.0-only
"""The one-command GPU trial: stage after stage (boot words, reboot, read, measure, judge) with a rollback on any failure.

Rollback = remove every intelgpu* word from the ESP cmdline, reboot, wait. A device that hangs for good cannot be
reached any more; the safeauto crash net then turns its next boot into a safe boot that strips the words by itself.
"""
import os
import time
from dataclasses import dataclass, field

import gpu_stages
import trial_device
import trial_esp
import trial_measure
import trial_metrics

DEFAULT_MIN_BUILD = 8803
DEFAULT_WINDOW_SECONDS = 10
# Rollback waits this long for a silent bridge in total, and for the device after the final reboot.
RESTORE_PATIENCE_SECONDS = 30 * 60
RESTORE_WAIT_SECONDS = 20 * 60
EXIT_OK, EXIT_FAILED, EXIT_LOCKED = 0, 1, 2
HEX_DIAG_KEYS = ("rcs_acthd", "rcs_ipehr", "rcs_eir", "rcs_px_bg", "rcs_px_solid", "rcs_px_blend", "rcs_px_blend_bg",
                 "rcs_px_first", "rcs_3d_acthd", "rcs_3d_ipehr", "rcs_3d_eir", "rcx_l3alloc", "rcx_l3alloc_pre", "rcx_gt_mode",
                 "rcx_cache0", "rcx_cache1", "rcx_csc1", "rcx_csc3", "rcx_ff2", "rcx_csdbg2", "rcx_fault", "rcx_tlb0", "rcx_tlb1")


class LockBusy(RuntimeError):
    pass


@dataclass
class StageResult:
    name: str
    ok: bool
    fields: dict
    window: dict
    rows: list = field(default_factory=list)


@dataclass
class TrialContext:
    bridge: object
    device: object
    stages: tuple = ()
    out_dir: str = ""
    window_seconds: int = DEFAULT_WINDOW_SECONDS
    min_build: int = DEFAULT_MIN_BUILD
    skip_apply: bool = False
    wait_seconds: int = trial_device.DEFAULT_WAIT_SECONDS
    lock_path: str = ""
    owner: str = "gpu-trial"
    sleep: object = time.sleep
    clock: object = time.time
    say: object = print
    applied: bool = False

    def __post_init__(self):
        self.stages = self.stages or self.device.stage_order
        self.lock_path = self.lock_path or self.device.lock_file


def acquire_lock(path, owner):
    """Atomic like `set -C`: fails when anybody holds the device."""
    try:
        fd = os.open(path, os.O_CREAT | os.O_EXCL | os.O_WRONLY)
    except FileExistsError:
        with open(path) as handle:
            raise LockBusy("device lock %s is held: %s" % (path, handle.read().strip()))
    with os.fdopen(fd, "w") as handle:
        handle.write(owner + "\n")


def release_lock(path, owner):
    """Only the own entry is removed."""
    try:
        with open(path) as handle:
            mine = handle.read().strip() == owner
    except FileNotFoundError:
        return
    if mine:
        os.remove(path)


def reboot_and_wait(ctx, wait_seconds=0):
    trial_device.reboot(ctx.bridge)
    limit = wait_seconds or ctx.wait_seconds
    ctx.say(trial_device.wait_for_device(ctx.bridge, limit, ctx.sleep, ctx.clock).replace("\n", " | ")[:200])


def set_words(ctx, words):
    """Make the trial words of the ESP cmdline exactly `words` (everything else stays)."""
    current = trial_esp.trial_words_in(trial_esp.current_cmdline(ctx.bridge, ctx.device))
    stale = [w for w in current if w not in words]
    if stale or [w for w in words if w not in current]:
        trial_esp.change_words(ctx.bridge, ctx.device, words, stale)


def preflight(ctx):
    version = trial_esp.device_text(ctx.bridge, "/bin/cat /proc/version")
    ctx.say("device: " + version.replace("\n", " | ")[:200])
    if not ctx.skip_apply and trial_device.build_of(version) < ctx.min_build:
        ctx.say("build below %d: applying the feed" % ctx.min_build)
        trial_device.apply_update(ctx.bridge, ctx.say, ctx.sleep, ctx.clock)
        ctx.applied = True
        set_words(ctx, ())
        reboot_and_wait(ctx)
        trial_device.wait_promoted(ctx.bridge, ctx.say, ctx.sleep, ctx.clock)
    else:
        set_words(ctx, ())


def measure_window(ctx):
    before = trial_measure.snapshot(ctx.bridge)
    ctx.sleep(ctx.window_seconds)
    return trial_measure.delta(before, trial_measure.snapshot(ctx.bridge))


def format_fields(fields):
    parts = []
    for key, value in sorted(fields.items()):
        if key in HEX_DIAG_KEYS and isinstance(value, int):
            parts.append("%s=0x%08x" % (key, value))
        else:
            parts.append("%s=%s" % (key, value))
    return " ".join(parts)


def run_stage(ctx, stage):
    ctx.say("== stage %s: words [%s] - %s ==" % (stage.name, " ".join(stage.words), stage.note))
    set_words(ctx, stage.words)
    reboot_and_wait(ctx)
    if stage.settle_seconds:
        ctx.sleep(stage.settle_seconds)
    fields = trial_measure.read_intelgpu(ctx.bridge, stage.prefixes)
    ctx.say("  fields: " + format_fields(fields))
    window = measure_window(ctx)
    rows = gpu_stages.judge(stage, fields)
    for ok, label, detail in rows:
        ctx.say("  %s %s: %s" % ("OK  " if ok else "FAIL", label, detail))
    return StageResult(stage.name, gpu_stages.stage_ok(rows), fields, window, rows)


def run_stages(ctx, results):
    """Runs the stages in order; a failed stage marked fatal stops the run. Returns True while everything passed."""
    clean = True
    for name in ctx.stages:
        stage = ctx.device.stage_table[name]
        if not stage.available:
            ctx.say("== stage %s skipped: %s ==" % (name, stage.note))
            continue
        results.append(run_stage(ctx, stage))
        if not results[-1].ok:
            clean = False
            if stage.fatal:
                break
    return clean


def restore(ctx):
    """Words off, reboot, wait. A silent bridge is waited out and retried (the Surface Wi-Fi came back by itself after
    17 minutes on 17.12.2026); False when the device could not be brought back (hard reset needed)."""
    deadline = ctx.clock() + RESTORE_PATIENCE_SECONDS
    while True:
        try:
            set_words(ctx, ())
            reboot_and_wait(ctx, RESTORE_WAIT_SECONDS)
            return True
        except trial_esp.BridgeSilent as err:
            left = deadline - ctx.clock()
            if left <= 0:
                ctx.say("ROLLBACK FAILED (%s): the device stayed silent, it needs a hard reset; safeauto turns the next boot into a safe boot" % err)
                return False
            ctx.say("rollback: the device is silent (%s); waiting for the bridge, then retrying" % err)
            if not wait_for_bridge(ctx, left):
                ctx.say("ROLLBACK FAILED: the bridge never came back, the device needs a hard reset; safeauto turns the next boot into a safe boot")
                return False
        except Exception as err:
            ctx.say("ROLLBACK FAILED (%s): the device needs a hard reset; safeauto turns the next boot into a safe boot" % err)
            return False


def wait_for_bridge(ctx, limit_seconds):
    try:
        trial_device.wait_for_device(ctx.bridge, limit_seconds, ctx.sleep, ctx.clock, settle=0)
        return True
    except trial_device.DeviceTimeout:
        return False


def finish(ctx, results):
    metrics = trial_metrics.collect(results, ctx.device.label)
    if ctx.out_dir:
        ctx.say("metrics: " + trial_metrics.write(ctx.out_dir, metrics))
    for line in trial_metrics.calls(metrics):
        ctx.say(line)


def run_trial(ctx):
    """Exit code 0 only when every stage passed and the device is back on default words."""
    try:
        acquire_lock(ctx.lock_path, ctx.owner)
    except LockBusy as err:
        ctx.say(str(err))
        return EXIT_LOCKED
    results, clean = [], False
    try:
        preflight(ctx)
        clean = run_stages(ctx, results)
    except Exception as err:
        ctx.say("ERROR: %s" % err)
    finally:
        try:
            restored = restore(ctx)
            finish(ctx, results)
        finally:
            release_lock(ctx.lock_path, ctx.owner)
    if clean and restored:
        if ctx.applied:
            trial_esp.device_text(ctx.bridge, "/bin/ota confirm")
        ctx.say("trial passed")
        return EXIT_OK
    return EXIT_FAILED
