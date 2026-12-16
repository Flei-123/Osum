# SPDX-License-Identifier: GPL-2.0-only
"""Device lifecycle for the GPU trial: feed apply, reboot and wait. Time sources are injectable so the selftest runs fast."""
import re
import time

from trial_esp import device_text

POLL_SECONDS = 15
# The bridge still reports the old session for a while after /bin/reboot, so the first poll waits.
REBOOT_SETTLE_SECONDS = 25
WAIT_POLL_SECONDS = 5
APPLY_LIMIT_SECONDS = 45 * 60
DEFAULT_WAIT_SECONDS = 300
BUILD_PATTERN = re.compile(r"build\s*(\d+)")
LOG_LINE_CHARS = 300
# A second `apply bg` over a staged update fails and replaces the log, so "pending trial" is the lasting sign of a staged update.
STAGED_MARKERS = ("restart to install", "pending trial of build")
RUNNING_MARKER = "apply running"
PENDING_MARKER = "pending trial"
PROMOTE_LIMIT_SECONDS = 15 * 60


class DeviceTimeout(RuntimeError):
    pass


def build_of(version_text):
    """The feed build number printed by /proc/version, or 0 when it is not recognisable."""
    match = BUILD_PATTERN.search(version_text)
    return int(match.group(1)) if match else 0


def is_staged(status):
    """The staged line is the LAST line of a long status (fetch log first), so it must be looked up in the full text, never in a shortened copy."""
    return any(marker in status for marker in STAGED_MARKERS) and RUNNING_MARKER not in status


def apply_update(bridge, log, sleep=time.sleep, clock=time.time, limit=APPLY_LIMIT_SECONDS):
    """Start `ota system apply bg` and poll until the update is staged; `log` is a callable taking one line."""
    log(device_text(bridge, "/bin/ota system apply bg"))
    start = clock()
    while clock() - start < limit:
        status = device_text(bridge, "/bin/ota system status")
        log("%d %s" % (clock() - start, status.replace("\n", " | ")[:LOG_LINE_CHARS]))
        if is_staged(status):
            return
        sleep(POLL_SECONDS)
    raise DeviceTimeout("update was not staged within %d s" % limit)


def is_promoted(status):
    return PENDING_MARKER not in status and RUNNING_MARKER not in status


def wait_promoted(bridge, log, sleep=time.sleep, clock=time.time, limit=PROMOTE_LIMIT_SECONDS):
    """osboot lets a staged update boot only a few times and the stages reboot more often: without this wait the third
    stage boot falls back to the old kernel (seen 16.12.2026) and the stage reads fields that kernel does not have."""
    start = clock()
    while clock() - start < limit:
        status = device_text(bridge, "/bin/ota system status")
        log("%d %s" % (clock() - start, status.replace("\n", " | ")[:LOG_LINE_CHARS]))
        if is_promoted(status):
            return
        sleep(POLL_SECONDS)
    raise DeviceTimeout("the update was not promoted within %d s" % limit)


def reboot(bridge):
    return device_text(bridge, '/bin/sh -c "/bin/reboot &"')


def wait_for_device(bridge, limit_seconds, sleep=time.sleep, clock=time.time, settle=REBOOT_SETTLE_SECONDS):
    """After a reboot: wait until /proc/version answers again; returns its text."""
    sleep(settle)
    start = clock()
    while clock() - start < limit_seconds:
        if bridge.online():
            version = device_text(bridge, "/bin/cat /proc/version")
            if "build" in version:
                return version
        sleep(WAIT_POLL_SECONDS)
    raise DeviceTimeout("device did not answer within %d s" % limit_seconds)
