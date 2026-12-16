#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Surface GPU boot-trial helper (docs/INTEL-GPU.md sections 16, 19.2, 19.3).

  gpu_trial.py apply LOGFILE   start `ota system apply bg` and poll until the update is staged (run it under setsid)
  gpu_trial.py words add W...  append boot words to the cmdline of the default ESP entry (saves osboot.bak first)
  gpu_trial.py words clean     remove the GPU trial words again
  gpu_trial.py read            print the GPU fields; every reply stays below 2 KB (the bridge stalls above that)
  gpu_trial.py reboot
  gpu_trial.py wait SECONDS    after a reboot: wait until the device answers /proc/version again and print it (run it under setsid for long waits)
  gpu_trial.py selftest        offline check of the cfg editor

The device lock /root/jarvis/data/surface-device.owner must be yours. Never grep /proc/gpu over the bridge (stalls 150 s).
"""
import base64
import sys
import time

from bridge import Bridge
from fake_bridge import FakeBridge

DEVICE = "osum-d419eb43da00"
TRIAL_WORDS = ("intelgpublit", "intelgpuddb")
READ_PATTERNS = ("blit_", "hang_", "ppgtt_status", "ppgtt_bad", "flip_status", "fallback_reason", "hw_cursor", "cursor_status", "cursor_alloc", "default=")
POLL_SECONDS = 15
# The bridge still reports the old session for a while after /bin/reboot, so the first poll waits.
REBOOT_SETTLE_SECONDS = 25
WAIT_POLL_SECONDS = 5
POLL_LIMIT_SECONDS = 45 * 60
ESP = "/sysesp"


def edit_cmdline(cfg, add, remove):
    """Return cfg with `add` appended to and `remove` dropped from the cmdline of the entry `default N` selects."""
    lines = cfg.split("\n")
    default = 1
    for line in lines:
        if line.startswith("default "):
            default = int(line.split()[1])
    entry, out = 0, []
    for line in lines:
        if line.startswith("entry "):
            entry += 1
        if entry == default and line.startswith("cmdline "):
            words = [w for w in line.split()[1:] if w not in remove]
            words += [w for w in add if w not in words]
            line = "cmdline " + " ".join(words)
        out.append(line)
    return "\n".join(out)


def device_text(bridge, command):
    reply = bridge.run(command)
    return reply.body if reply.exit_code == 0 else "(exit %s) %s" % (reply.exit_code, reply.body)


def with_esp(bridge, action):
    device_text(bridge, '/bin/sh -c "echo unlock nvme0 > /dev/wlock"')
    device_text(bridge, "/bin/mount /dev/nvme0p2 %s vfat" % ESP)
    try:
        action()
    finally:
        device_text(bridge, "/bin/umount " + ESP)
        device_text(bridge, '/bin/sh -c "echo lock all > /dev/wlock"')


def change_words(bridge, add, remove):
    def action():
        cfg = bridge.read(ESP + "/osboot.cfg").body
        new = edit_cmdline(cfg, add, remove)
        if not new.endswith("\n"):
            new += "\n"
        device_text(bridge, "/bin/cp %s/osboot.cfg %s/osboot.bak" % (ESP, ESP))
        bridge.job("write", "/tmp/osboot.new", "b64:" + base64.b64encode(new.encode()).decode())
        size = device_text(bridge, "/bin/wc /tmp/osboot.new").split()
        if not size or int(size[2]) != len(new.encode()):
            raise RuntimeError("osboot.new has the wrong size: %s" % size)
        device_text(bridge, "/bin/cp /tmp/osboot.new %s/osboot.cfg" % ESP)
        device_text(bridge, '/bin/sh -c "echo 0 > %s/osboot.try"' % ESP)
        device_text(bridge, "/bin/rm /tmp/osboot.new")
        print(device_text(bridge, "/bin/grep cmdline %s/osboot.cfg" % ESP))
    with_esp(bridge, action)


def apply_update(bridge, logfile):
    log = open(logfile, "a", buffering=1)
    log.write(device_text(bridge, "/bin/ota system apply bg") + "\n")
    start = time.time()
    while time.time() - start < POLL_LIMIT_SECONDS:
        status = device_text(bridge, "/bin/ota system status").replace("\n", " | ")[:300]
        log.write("%d %s\n" % (time.time() - start, status))
        if "staged" in status or "restart to install" in status:
            log.write("STAGED\n")
            return
        time.sleep(POLL_SECONDS)
    log.write("TIMEOUT\n")


def wait_for_device(bridge, limit_seconds):
    time.sleep(REBOOT_SETTLE_SECONDS)
    start = time.time()
    while time.time() - start < limit_seconds:
        if bridge.online():
            version = device_text(bridge, "/bin/cat /proc/version")
            if "build" in version:
                print("back after %d s: %s" % (time.time() - start + REBOOT_SETTLE_SECONDS, version.replace("\n", " | ")[:200]))
                return
        time.sleep(WAIT_POLL_SECONDS)
    raise SystemExit("device did not answer within %d s" % limit_seconds)


def read_fields(bridge):
    for pattern in READ_PATTERNS:
        print(device_text(bridge, "/bin/grep %s /proc/intelgpu" % pattern))


def selftest():
    cfg = "lang de\ndefault 2\n\nentry A\ncmdline x safeauto\n\nentry B\ncmdline x safeauto intelgpuddb\n"
    out = edit_cmdline(cfg, ("intelgpublit",), ("intelgpuddb",))
    assert "entry A\ncmdline x safeauto\n" in out, out
    assert "cmdline x safeauto intelgpublit\n" in out, out
    assert edit_cmdline(out, (), TRIAL_WORDS) == cfg.replace("safeauto intelgpuddb", "safeauto"), out
    assert edit_cmdline(cfg, ("intelgpuddb",), ()) == cfg, "adding a present word must not duplicate it"
    selftest_device_flow(cfg)
    print("selftest ok")


def selftest_device_flow(cfg):
    """Run the ESP edit against the in-memory device: add, clean, and a failing size check that must still unmount and lock."""
    cfg_path = ESP + "/osboot.cfg"
    fake = FakeBridge({cfg_path: cfg})
    change_words(fake, ("intelgpublit",), ())
    assert fake.files[cfg_path] == edit_cmdline(cfg, ("intelgpublit",), ()), fake.files[cfg_path]
    assert fake.files[ESP + "/osboot.bak"] == cfg and fake.files[ESP + "/osboot.try"] == "0\n"
    assert "/tmp/osboot.new" not in fake.files and not fake.mounted and not fake.unlocked
    change_words(fake, (), TRIAL_WORDS)
    assert fake.files[cfg_path] == cfg.replace("safeauto intelgpuddb", "safeauto"), fake.files[cfg_path]

    class ShortWrite(FakeBridge):
        def job(self, kind, target="", value=""):
            super().job(kind, target, value)
            self.files[target] = self.files[target][:-1]
            return self.reply()

    broken = ShortWrite({cfg_path: cfg})
    try:
        change_words(broken, ("intelgpublit",), ())
    except RuntimeError:
        pass
    else:
        raise AssertionError("a short write must be refused")
    assert broken.files[cfg_path] == cfg and not broken.mounted and not broken.unlocked


def main(argv):
    if argv[:1] == ["selftest"]:
        return selftest()
    bridge = Bridge(device=DEVICE)
    if argv[:1] == ["wait"] and len(argv) == 2:
        return wait_for_device(bridge, int(argv[1]))
    if not bridge.online():
        raise SystemExit("device %s is offline" % DEVICE)
    if argv[:2] == ["words", "add"]:
        change_words(bridge, argv[2:], ())
    elif argv[:2] == ["words", "clean"]:
        change_words(bridge, (), TRIAL_WORDS)
    elif argv[:1] == ["apply"] and len(argv) == 2:
        apply_update(bridge, argv[1])
    elif argv[:1] == ["read"]:
        read_fields(bridge)
    elif argv[:1] == ["reboot"]:
        print(device_text(bridge, '/bin/sh -c "/bin/reboot &"'))
    else:
        raise SystemExit(__doc__)


if __name__ == "__main__":
    main(sys.argv[1:])
