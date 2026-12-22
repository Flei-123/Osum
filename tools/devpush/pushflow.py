"""Swap one program on a device and go back if the new one does not stay up."""

import hashlib
import time

import targets
from device import CHUNK_BYTES, DeviceError

STAGE_ROOT = "/var/devpush"
SETTLE_SECONDS = 5


def stage_dir(program):
    return "%s/%s" % (STAGE_ROOT, program)


def backup_path(program, target):
    return "%s/prev%s" % (stage_dir(program), target.replace("/", "-"))


def installed_targets(device, program):
    found = [path for path in targets.candidates(program) if device.exists(path)]
    if not found:
        raise DeviceError("%s is not installed on the device; a new program needs the OTA feed" % program)
    return found


def upload(device, program, payload):
    """Puts `payload` into the stage directory and proves it arrived unchanged."""
    folder = stage_dir(program)
    device.make_dirs(folder)
    parts = []
    for offset in range(0, len(payload), CHUNK_BYTES):
        name = "part%02d" % len(parts)
        device.write("%s/%s" % (folder, name), payload[offset:offset + CHUNK_BYTES])
        parts.append(name)
    staged = folder + "/new"
    device.sh("cd %s && cat %s > new && rm %s" % (folder, " ".join(parts), " ".join(parts)))
    if device.sha256(staged) != hashlib.sha256(payload).hexdigest():
        raise DeviceError("checksum mismatch after the upload, nothing was changed")
    return staged


def place(device, source, target):
    # WHY: a copy next to the target plus `mv` never leaves a half written program behind.
    device.sh("cp {0} {1}.push && chmod 755 {1}.push && mv {1}.push {1}".format(source, target))
    if device.sha256(target) != device.sha256(source):
        raise DeviceError("checksum mismatch on " + target)


def instances(device, program, paths):
    """(pid, command line) of the running app instances. Plain command line tools are left alone."""
    supervised = targets.SUPERVISED.get(program)
    names = {"start", program, supervised}
    found = []
    for pid, state, name in device.processes():
        if state == "zombie" or name not in names:
            continue
        if name == supervised:
            found.append((pid, ""))
            continue
        command = device.cmdline(pid)
        if command.split(" ")[0] in [path for path in paths if path.startswith("/apps/")]:
            found.append((pid, command))
    return found


def restart(device, program, paths, running, sleep=time.sleep):
    """Ends the running instances and brings them back. False when the program did not come up again."""
    if not running:
        return True
    # What runs now, not what ran before: after a failed start the old process ids are gone.
    old = {pid for pid, _ in instances(device, program, paths)}
    for pid in sorted(old):
        device.sh("kill %d" % pid)
    for command in sorted({command for _, command in running if command}):
        device.sh("%s > /tmp/devpush.log 2>&1 &" % command)
    sleep(SETTLE_SECONDS)
    return any(pid not in old for pid, _ in instances(device, program, paths))


def require_allowed(device, program):
    if program in targets.PROTECTED:
        raise DeviceError("%s is protected, ship it through the OTA feed" % program)
    if not device.dev_mode_active():
        raise DeviceError("developer mode is not active on the device")


def push(device, program, payload, log=print, sleep=time.sleep):
    require_allowed(device, program)
    paths = installed_targets(device, program)
    digest = hashlib.sha256(payload).hexdigest()
    if all(device.sha256(path) == digest for path in paths):
        log("%s is already current on the device" % program)
        return
    staged = upload(device, program, payload)
    for path in paths:
        device.sh("cp %s %s" % (path, backup_path(program, path)))
    running = instances(device, program, paths)
    for path in paths:
        place(device, staged, path)
        log("replaced " + path)
    device.sh("rm " + staged)
    if restart(device, program, paths, running, sleep):
        log("restarted %d instance(s)" % len(running) if running else "not running, the next start uses the new build")
        return
    restore(device, program, paths, log)
    restart(device, program, paths, running, sleep)
    raise DeviceError("%s did not stay up, the previous version is back" % program)


def restore(device, program, paths, log=print):
    for path in paths:
        backup = backup_path(program, path)
        if not device.exists(backup):
            raise DeviceError("no previous version of " + path)
        place(device, backup, path)
        log("restored " + path)


def rollback(device, program, log=print, sleep=time.sleep):
    require_allowed(device, program)
    paths = installed_targets(device, program)
    running = instances(device, program, paths)
    restore(device, program, paths, log)
    if not restart(device, program, paths, running, sleep):
        raise DeviceError("%s did not come up again after the rollback" % program)
