# SPDX-License-Identifier: GPL-2.0-only
"""Offline selftests of the GPU trial against the in-memory devices (no bridge, no sleeping, a few seconds)."""
import contextlib
import io
import json
import os
import tempfile

import fake_surface
import trial_device
import trial_devices
import trial_esp
import trial_run
from bridge import Reply
from fake_bridge import ESP, FakeBridge
from fake_surface import CFG, FakeSurface

TRIAL_WORDS = ("intelgpublit", "intelgpuddb")


def check_cmdline_editor():
    cfg = "lang de\ndefault 2\n\nentry A\ncmdline x safeauto\n\nentry B\ncmdline x safeauto intelgpuddb\n"
    out = trial_esp.edit_cmdline(cfg, ("intelgpublit",), ("intelgpuddb",))
    assert "entry A\ncmdline x safeauto\n" in out, out
    assert "cmdline x safeauto intelgpublit\n" in out, out
    assert trial_esp.edit_cmdline(out, (), TRIAL_WORDS) == cfg.replace("safeauto intelgpuddb", "safeauto"), out
    assert trial_esp.edit_cmdline(cfg, ("intelgpuddb",), ()) == cfg, "adding a present word must not duplicate it"
    assert trial_esp.entry_cmdline(cfg) == "x safeauto intelgpuddb"
    return cfg


def check_esp_flow(cfg):
    """Run the ESP edit against the in-memory device: add, clean, and a failing size check that must still unmount and lock."""
    fake = FakeBridge({ESP + "/osboot.cfg": cfg})
    with contextlib.redirect_stdout(io.StringIO()):
        trial_esp.change_words(fake, trial_devices.SURFACE, ("intelgpublit",), ())
    path = ESP + "/osboot.cfg"
    assert fake.files[path] == trial_esp.edit_cmdline(cfg, ("intelgpublit",), ()), fake.files[path]
    assert fake.files[ESP + "/osboot.bak"] == cfg and fake.files[ESP + "/osboot.try"] == "0\n"
    assert "/tmp/osboot.new" not in fake.files and not fake.mounted and not fake.unlocked
    with contextlib.redirect_stdout(io.StringIO()):
        trial_esp.change_words(fake, trial_devices.SURFACE, (), TRIAL_WORDS)
    assert fake.files[path] == cfg.replace("safeauto intelgpuddb", "safeauto"), fake.files[path]

    class ShortWrite(FakeBridge):
        def job(self, kind, target="", value=""):
            super().job(kind, target, value)
            self.files[target] = self.files[target][:-1]
            return self.reply()

    broken = ShortWrite({path: cfg})
    try:
        trial_esp.change_words(broken, trial_devices.SURFACE, ("intelgpublit",), ())
    except RuntimeError:
        pass
    else:
        raise AssertionError("a short write must be refused")
    assert broken.files[path] == cfg and not broken.mounted and not broken.unlocked
    check_truncated_copy(cfg)
    check_unmount_failure(cfg)


def check_truncated_copy(cfg):
    """A copy that lands cut off on the ESP must never replace the live config, and the staging file must not stay."""
    class CutCopy(FakeBridge):
        def run(self, command):
            reply = super().run(command)
            if command.startswith("/bin/cp /tmp/osboot.new "):
                target = command.split()[2]
                self.files[target] = self.files[target][: len(self.files[target]) // 2]
            return reply

    path = ESP + "/osboot.cfg"
    cut = CutCopy({path: cfg})
    try:
        with contextlib.redirect_stdout(io.StringIO()):
            trial_esp.change_words(cut, trial_devices.SURFACE, ("intelgpublit",), ())
    except RuntimeError:
        pass
    else:
        raise AssertionError("a cut-off copy must be refused")
    assert cut.files[path] == cfg, "the live config must stay untouched"
    assert ESP + "/" + trial_esp.STAGING_NAME not in cut.files and not cut.mounted and not cut.unlocked


def check_unmount_failure(cfg):
    """An ESP that never unmounts must be an error (the edit is not flushed), a flaky one must be retried."""
    class StuckMount(FakeBridge):
        refusals = 0

        def run(self, command):
            if command.startswith("/bin/umount") and self.refusals > 0:
                self.refusals -= 1
                return self.reply("umount: cannot unmount\n", 1)
            return super().run(command)

    saved = trial_esp.UMOUNT_RETRY_SECONDS
    trial_esp.UMOUNT_RETRY_SECONDS = 0
    try:
        flaky = StuckMount({ESP + "/osboot.cfg": cfg})
        flaky.refusals = trial_esp.UMOUNT_TRIES - 1
        with contextlib.redirect_stdout(io.StringIO()):
            trial_esp.change_words(flaky, trial_devices.SURFACE, ("intelgpublit",), ())
        stuck = StuckMount({ESP + "/osboot.cfg": cfg})
        stuck.refusals = 100
        try:
            with contextlib.redirect_stdout(io.StringIO()):
                trial_esp.change_words(stuck, trial_devices.SURFACE, ("intelgpublit",), ())
        except trial_esp.EspNotFlushed:
            assert not stuck.unlocked
        else:
            raise AssertionError("a failed umount must not pass silently")
    finally:
        trial_esp.UMOUNT_RETRY_SECONDS = saved


class Run:
    """One trial run against a FakeSurface with a virtual clock; `lines` collects what the trial printed."""

    def __init__(self, fake, stages=(), lock_taken=False, device=trial_devices.SURFACE, **options):
        self.fake, self.lines, self.now = fake, [], [0]
        self.dir = tempfile.mkdtemp(prefix="gpu-trial-selftest-")
        self.lock = os.path.join(self.dir, "owner")
        if lock_taken:
            with open(self.lock, "w") as handle:
                handle.write("another-worker\n")
        self.ctx = trial_run.TrialContext(
            bridge=fake, device=device, stages=stages, out_dir=os.path.join(self.dir, "out"), lock_path=self.lock, owner="selftest", sleep=self.sleep, clock=lambda: self.now[0],
            say=self.lines.append, **options)

    def sleep(self, seconds):
        self.now[0] += seconds

    def go(self):
        with contextlib.redirect_stdout(io.StringIO()):
            self.code = trial_run.run_trial(self.ctx)
        return self

    def metrics(self):
        path = os.path.join(self.dir, "out", "metrics.json")
        return {m["key"]: m for m in json.load(open(path))} if os.path.exists(path) else {}

    def clean_exit(self):
        assert not self.fake.words_now() or self.fake.down_left > 0 or not self.fake.booted, self.fake.files[CFG]
        assert not self.fake.mounted and not self.fake.unlocked, "ESP left mounted or unlocked"
        assert not os.path.exists(self.lock) or open(self.lock).read().strip() != "selftest", "own lock was not released"


def check_staged_detection():
    refused = "system: installed build 8759\nsystem: pending trial of build \ncount=8825\nsystem: apply failed\nota: a trial is running or pending, confirm or restart first\n"
    assert trial_device.is_staged(fake_surface.OTA_STATUS_STAGED) and trial_device.is_staged(refused)
    assert not trial_device.is_staged(fake_surface.OTA_STATUS_RUNNING)
    assert not trial_device.is_staged("system: installed build 8759\nsystem: no update pending\n")


def check_green_run():
    run = Run(FakeSurface(build=8759)).go()
    assert run.code == 0, run.lines
    run.clean_exit()
    assert FakeSurface.words_now(run.fake) == [], "words must be cleaned at the end"
    assert run.fake.build == 8803 and "/bin/ota confirm" in run.fake.commands
    assert run.fake.reboots_unpromoted == 1, "only the apply reboot may happen before the kernel is promoted: %d" % run.fake.reboots_unpromoted
    metrics = run.metrics()
    assert metrics["Surface compose us avg base"]["value"] == 1500.0, metrics
    assert metrics["Surface compose us avg uc"]["value"] == 900.0 and metrics["Surface compose us avg wb"]["value"] == 400.0, metrics
    assert metrics["Surface BCS blit hang recovery"]["value"] == 1 and metrics["Surface coherence write"]["value"] == 1, metrics
    assert metrics["Surface idle CPU"]["value"] == 2.0 and metrics["Surface temperature"]["value"] == 41.5, metrics
    assert metrics["Surface BCS hang watchdog ms"]["value"] == 12.0, metrics
    assert any(line.startswith('project_metric project=orientos key="Surface idle CPU"') for line in run.lines), run.lines
    assert run.fake.max_reply < 2048


def check_hp_run():
    """The HP profile: its own ESP disk, the Gen9 stage list (no deliberate hang), HP metric names."""
    fake = FakeSurface(build=8759, gen9=True)
    run = Run(fake, device=trial_devices.HP).go()
    assert run.code == 0, run.lines
    run.clean_exit()
    assert "/bin/mount /dev/sda1 /sysesp vfat" in fake.log and '/bin/sh -c "echo unlock sda > /dev/wlock"' in fake.log, fake.log
    assert not any("nvme0" in command for command in fake.log), "the HP must never touch the Surface disk"
    assert not any("stage hang" in line for line in run.lines), run.lines
    metrics = run.metrics()
    assert metrics["HP compose us avg base"]["value"] == 1500.0 and metrics["HP compose us avg uc"]["value"] == 900.0, metrics
    assert not [key for key in metrics if key.startswith("Surface")], metrics
    assert not any("BCS blit hang recovery" in key for key in metrics), "no hang test on Gen9"
    assert os.path.basename(run.ctx.lock_path) == "owner", "the selftest lock override must win over the device lock"
    assert trial_devices.HP.lock_file != trial_devices.SURFACE.lock_file


def check_hang_rolls_back():
    fake = FakeSurface(build=8803)
    fake.override = ("intelgpublit", {"hang_test": 3})
    run = Run(fake).go()
    assert run.code == 1, run.lines
    run.clean_exit()
    assert FakeSurface.words_now(fake) == [] and not any("stage coh" in line for line in run.lines), run.lines
    assert "Surface BCS blit hang recovery" in run.metrics() and run.metrics()["Surface BCS blit hang recovery"]["value"] == 0
    assert "/bin/ota confirm" not in fake.commands, "a failed trial must not confirm the update"


def check_rcs_run():
    """The render engine stage only runs when asked for, reads the rcs_ fields and rolls the word back like every other stage."""
    fake = FakeSurface(build=8803)
    run = Run(fake, stages=("base", "rcs")).go()
    assert run.code == 0, run.lines
    run.clean_exit()
    assert any("stage rcs" in line for line in run.lines), run.lines
    assert FakeSurface.words_now(fake) == [], "the render word must not stay on the ESP"
    assert not any("skipped" in line for line in run.lines), "the rcs stage must not be skipped any more"


def check_rcs_failure_rolls_back():
    fake = FakeSurface(build=8803)
    fake.override = ("intelgpurcs", {"rcs_status": 5, "rcs_magic": 0, "rcs_hangs": 1, "rcs_hang_test": 0})
    run = Run(fake, stages=("base", "rcs", "coh")).go()
    assert run.code == 1, run.lines
    run.clean_exit()
    assert FakeSurface.words_now(fake) == [] and not any("stage coh" in line for line in run.lines), "a fatal rcs failure stops the run"
    assert "/bin/ota confirm" not in fake.commands, "a failed trial must not confirm the update"


def check_device_never_returns():
    fake = FakeSurface(build=8803)
    fake.never_up_after = 1
    run = Run(fake, stages=("base", "hang")).go()
    assert run.code == 1 and any("ROLLBACK FAILED" in line for line in run.lines), run.lines
    assert not os.path.exists(run.lock), "the lock must be released even when the device is gone"
    assert not fake.mounted and not fake.unlocked


class SilentOnce(FakeSurface):
    """The bridge dies on the size check of the rollback write (exactly the failure seen on 17.12.2026) and returns later."""

    def __init__(self, **options):
        super().__init__(**options)
        self.silent_done = False
        self.silent_armed = False

    def run(self, command):
        if command.startswith("/bin/wc /tmp/osboot.new") and self.silent_armed and not self.silent_done:
            self.silent_done = True
            self.down_left = 6
            return Reply(0, "timeout", "")
        return super().run(command)

    def reboot(self):
        super().reboot()
        self.silent_armed = bool(self.booted)


def check_silent_bridge_is_waited_out():
    fake = SilentOnce(build=8803)
    run = Run(fake, stages=("base", "hang")).go()
    assert fake.silent_done, "the silent reply was never injected"
    assert run.code == 0, run.lines
    assert any("device is silent" in line for line in run.lines), run.lines
    assert not any("ROLLBACK FAILED" in line for line in run.lines), run.lines
    assert FakeSurface.words_now(fake) == [], "the retry must still remove the trial words"
    run.clean_exit()


def check_unreadable_boot_config_is_refused():
    class Timeout(FakeSurface):
        def read(self, path):
            return Reply(0, "timeout", "")

    broken = Timeout(build=8803)
    try:
        trial_esp.change_words(broken, trial_devices.SURFACE, ("intelgpublit",), ())
    except trial_esp.BridgeSilent:
        pass
    else:
        raise AssertionError("an empty osboot.cfg read must not be edited and written back")
    assert "/bin/cp /tmp/osboot.new" not in " ".join(broken.commands) and not broken.mounted and not broken.unlocked


def check_lock_busy():
    fake = FakeSurface(build=8803)
    run = Run(fake, lock_taken=True).go()
    assert run.code == trial_run.EXIT_LOCKED, run.lines
    assert fake.commands == [] and open(run.lock).read().strip() == "another-worker", "a busy lock must leave device and lock untouched"


def check_lock_released_when_metrics_fail():
    """An out dir that cannot be created fails the run loudly, but never leaves the device lock behind."""
    run = Run(FakeSurface(build=8803), stages=("base",))
    run.ctx.out_dir = os.path.join("/proc", "gpu-trial-selftest-missing", "out")
    try:
        run.go()
    except OSError:
        pass
    else:
        raise AssertionError("an unwritable out dir must surface as an error")
    run.clean_exit()


def check_residual_words():
    fake = FakeSurface(cmdline="osum safeauto intelgpuddb", build=8803)
    run = Run(fake, stages=("base",)).go()
    assert run.code == 0, run.lines
    assert "cursor_status" not in " ".join(run.lines), "base stage must run without the leftover cursor word"
    assert FakeSurface.words_now(fake) == []


def selftest():
    cfg = check_cmdline_editor()
    check_esp_flow(cfg)
    check_staged_detection()
    check_green_run()
    check_hp_run()
    check_hang_rolls_back()
    check_rcs_run()
    check_rcs_failure_rolls_back()
    check_device_never_returns()
    check_silent_bridge_is_waited_out()
    check_unreadable_boot_config_is_refused()
    check_lock_busy()
    check_lock_released_when_metrics_fail()
    check_residual_words()
    print("selftest ok")
