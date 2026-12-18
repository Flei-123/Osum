# SPDX-License-Identifier: GPL-2.0-only
"""Boot-word editing on the ESP of the device under trial (cmdline of the entry `default N` selects)."""
import base64
import time

ESP = "/sysesp"
TRIAL_PREFIX = "intelgpu"
# Never touched by the trial words: the crash net must stay armed while a trial word runs.
SAFETY_WORD = "safeauto"
# The device's FAT write cache is only flushed by a successful umount. A failed one (seen 18.12.: "cannot unmount") silently
# lost the edit at the following reboot, so it is retried and then treated as an error.
UMOUNT_TRIES = 4
UMOUNT_RETRY_SECONDS = 3
# Next to osboot.cfg on the FAT volume, so the final move stays on one volume. Not read by the boot loader.
STAGING_NAME = "osboot.nw"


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


def trial_words_in(cmdline):
    """Every intelgpu* word of a cmdline: the trial owns all of them."""
    return [w for w in cmdline.split() if w.startswith(TRIAL_PREFIX)]


class EspNotFlushed(RuntimeError):
    """The ESP could not be unmounted: the edit may still sit in the device's write cache, so a reboot would lose it."""


class BridgeSilent(RuntimeError):
    """The device did not answer a console command (bridge dead, e.g. Wi-Fi down): the caller may wait and retry."""


def device_text(bridge, command):
    reply = bridge.run(command)
    return reply.body if reply.exit_code == 0 else "(exit %s) %s" % (reply.exit_code, reply.body)


def run_checked(bridge, command):
    """Console output of a command that must succeed; a dead bridge is retryable, a failing command is an error."""
    reply = bridge.run(command)
    if reply.exit_code is None:
        raise BridgeSilent("no reply to: " + command)
    if reply.exit_code != 0:
        raise RuntimeError("device command failed (exit %s): %s %s" % (reply.exit_code, command, reply.body[:80]))
    return reply.body


def file_digest(bridge, path):
    return run_checked(bridge, "/bin/shasum " + path).split()[:1]


def install_config(bridge, source):
    """Replace osboot.cfg with `source` so that a failure at any step leaves the old, complete config in place.

    The copy goes to a staging file first and is compared by hash; only then it is moved over the live config. A cut-off
    copy (cache lost, disk full) is therefore never visible to the boot loader as osboot.cfg.
    """
    staged = ESP + "/" + STAGING_NAME
    run_checked(bridge, "/bin/cp %s %s" % (source, staged))
    if file_digest(bridge, staged) != file_digest(bridge, source):
        bridge.run("/bin/rm " + staged)
        raise RuntimeError("staged osboot.cfg differs from %s; the old config was kept" % source)
    run_checked(bridge, "/bin/mv %s %s/osboot.cfg" % (staged, ESP))


def unmount_esp(bridge):
    for attempt in range(UMOUNT_TRIES):
        if bridge.run("/bin/umount " + ESP).exit_code == 0:
            return True
        time.sleep(UMOUNT_RETRY_SECONDS)
    return False


def with_esp(bridge, device, action):
    device_text(bridge, '/bin/sh -c "echo unlock %s > /dev/wlock"' % device.wlock_disk)
    device_text(bridge, "/bin/mount %s %s vfat" % (device.esp_partition, ESP))
    try:
        result = action()
    finally:
        # Unmount and lock even when the action failed: a mounted, unlocked ESP must never outlive the trial.
        flushed = unmount_esp(bridge)
        device_text(bridge, '/bin/sh -c "echo lock all > /dev/wlock"')
    if not flushed:
        raise EspNotFlushed("umount %s failed %d times; do not reboot, the edit is not on disk" % (ESP, UMOUNT_TRIES))
    return result


def entry_cmdline(cfg):
    """The cmdline of the entry `default N` selects (empty when there is none)."""
    lines = cfg.split("\n")
    default = 1
    for line in lines:
        if line.startswith("default "):
            default = int(line.split()[1])
    entry, found = 0, ""
    for line in lines:
        if line.startswith("entry "):
            entry += 1
        if entry == default and line.startswith("cmdline "):
            found = line[len("cmdline "):]
    return found


def read_boot_config(bridge):
    """osboot.cfg text; a timed-out read has an empty body, which must never be mistaken for an empty config."""
    cfg = bridge.read(ESP + "/osboot.cfg").body
    if "entry " not in cfg:
        raise BridgeSilent("osboot.cfg could not be read: %r" % cfg[:60])
    return cfg


def current_cmdline(bridge, device):
    return entry_cmdline(with_esp(bridge, device, lambda: read_boot_config(bridge)))


def change_words(bridge, device, add, remove):
    def action():
        cfg = read_boot_config(bridge)
        new = edit_cmdline(cfg, add, remove)
        if not new.endswith("\n"):
            new += "\n"
        run_checked(bridge, "/bin/cp %s/osboot.cfg %s/osboot.bak" % (ESP, ESP))
        bridge.job("write", "/tmp/osboot.new", "b64:" + base64.b64encode(new.encode()).decode())
        size = device_text(bridge, "/bin/wc /tmp/osboot.new").split()
        if len(size) < 3 or not size[2].isdigit():
            # `(exit None)` or an empty body: the bridge died mid-write, nothing was copied to the ESP yet.
            raise BridgeSilent("no size reply for /tmp/osboot.new: %s" % size)
        if int(size[2]) != len(new.encode()):
            raise RuntimeError("osboot.new has the wrong size: %s" % size)
        install_config(bridge, "/tmp/osboot.new")
        device_text(bridge, '/bin/sh -c "echo 0 > %s/osboot.try"' % ESP)
        device_text(bridge, "/bin/rm /tmp/osboot.new")
        print(device_text(bridge, "/bin/grep cmdline %s/osboot.cfg" % ESP))
    with_esp(bridge, device, action)
    check_words_on_disk(bridge, device, add, remove)


def check_words_on_disk(bridge, device, add, remove):
    """Remount and read the cmdline back: the only proof that the edit survived the unmount."""
    words = current_cmdline(bridge, device).split()
    missing = [w for w in add if w not in words]
    left = [w for w in remove if w in words]
    if missing or left:
        raise EspNotFlushed("osboot.cfg read back without %s / still with %s" % (missing, left))
