# SPDX-License-Identifier: GPL-2.0-only
"""Boot-word editing on the ESP of the device under trial (cmdline of the entry `default N` selects)."""
import base64

ESP = "/sysesp"
TRIAL_PREFIX = "intelgpu"
# Never touched by the trial words: the crash net must stay armed while a trial word runs.
SAFETY_WORD = "safeauto"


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


def device_text(bridge, command):
    reply = bridge.run(command)
    return reply.body if reply.exit_code == 0 else "(exit %s) %s" % (reply.exit_code, reply.body)


def with_esp(bridge, device, action):
    device_text(bridge, '/bin/sh -c "echo unlock %s > /dev/wlock"' % device.wlock_disk)
    device_text(bridge, "/bin/mount %s %s vfat" % (device.esp_partition, ESP))
    try:
        return action()
    finally:
        # Unmount and lock even when the action failed: a mounted, unlocked ESP must never outlive the trial.
        device_text(bridge, "/bin/umount " + ESP)
        device_text(bridge, '/bin/sh -c "echo lock all > /dev/wlock"')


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


def current_cmdline(bridge, device):
    return entry_cmdline(with_esp(bridge, device, lambda: bridge.read(ESP + "/osboot.cfg").body))


def change_words(bridge, device, add, remove):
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
    with_esp(bridge, device, action)
