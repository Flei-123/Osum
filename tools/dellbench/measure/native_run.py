import json
import re
import os
import subprocess
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import vmstats

IDLE_SAMPLE_SECONDS = 15


def boot_seconds():
    text = subprocess.run(["systemd-analyze"], capture_output=True, text=True).stdout
    match = re.search(r"= ([\d.]+)(min|s)", text)
    return None if not match else float(match.group(1)) * (60 if match.group(2) == "min" else 1)


def sample():
    before = vmstats.read_host_ticks()
    time.sleep(IDLE_SAMPLE_SECONDS)
    after = vmstats.read_host_ticks()
    total = after[0] - before[0]
    busy = round(100 * (1 - (after[1] - before[1]) / total), 1)
    mem = subprocess.run(["free", "-m"], capture_output=True, text=True).stdout.splitlines()[1].split()
    return {"guest": "native", "boot_seconds": boot_seconds(), "host_busy_pct": busy,
            "host_load1": vmstats.read_loadavg(), "used_mib": int(mem[2])}


if __name__ == "__main__":
    print(json.dumps(sample()))
