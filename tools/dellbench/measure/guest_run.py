import json
import os
import subprocess
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import vmstats

BENCH_DIR = os.environ.get("BENCH_DIR", "/opt/osumbench")
SERIAL_LOG = os.path.join(BENCH_DIR, "serial.log")
READY_MARKERS = {"osum": b"desktop: autostart [screenreader serve]", "ubuntu": b"ubuntu-guest login:"}
BOOT_TIMEOUT_SECONDS = 240
SETTLE_SECONDS = 20
IDLE_SAMPLE_SECONDS = 15
POLL_SECONDS = 0.1


def vm_pid():
    out = subprocess.run(["systemctl", "show", "-p", "MainPID", "--value", "osumbench-vm"],
                         capture_output=True, text=True, check=True).stdout.strip()
    return int(out)


def wait_for_marker(marker):
    started = time.monotonic()
    while time.monotonic() - started < BOOT_TIMEOUT_SECONDS:
        with open(SERIAL_LOG, "rb") as serial:
            if marker in serial.read():
                return round(time.monotonic() - started, 2)
        time.sleep(POLL_SECONDS)
    return None


def run(guest, extra_args):
    subprocess.run([os.path.join(BENCH_DIR, "stop.sh")], check=True, capture_output=True)
    subprocess.run([os.path.join(BENCH_DIR, "start.sh"), "--guest", guest, "--display", "none", *extra_args],
                   check=True, capture_output=True)
    result = {"guest": guest, "boot_seconds": wait_for_marker(READY_MARKERS[guest])}
    if result["boot_seconds"] is not None:
        time.sleep(SETTLE_SECONDS)
        result.update(vmstats.sample_idle(vm_pid(), IDLE_SAMPLE_SECONDS))
    subprocess.run([os.path.join(BENCH_DIR, "stop.sh")], check=True, capture_output=True)
    return result


if __name__ == "__main__":
    print(json.dumps(run(sys.argv[1], sys.argv[2:])))
