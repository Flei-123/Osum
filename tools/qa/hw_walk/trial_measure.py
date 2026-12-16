# SPDX-License-Identifier: GPL-2.0-only
"""Device-side readings for the GPU trial. Every reply stays below 2 KB and /proc/gpu is never grepped directly:
the bridge stalls for 150 s on both (skill orientos-surface-gpu-boot-trial)."""
from gpu_stages import parse_fields
from trial_esp import device_text

GPU_COPY = "/tmp/gpu.txt"
SYSMON_COPY = "/tmp/sm.txt"
SYSMON_ROWS = 10
GPU_PREFIX = "gpu0."
CPU_COLUMN = 1
THERMAL_KEY = "temp_c="
COUNTER_KEYS = ("comp_n", "comp_us", "comp_us_max", "comp_slow", "comp_eng_ops", "comp_eng_fallback", "comp_eng_declined", "comp_eng_us")


def read_intelgpu(bridge, prefixes):
    """Fields of /proc/intelgpu whose names start with one of `prefixes`, one grep per prefix."""
    return parse_fields("".join(device_text(bridge, "/bin/grep %s /proc/intelgpu" % prefix) for prefix in prefixes))


def read_gpu_counters(bridge):
    """Cumulative compositor counters of /proc/gpu (comp_n, comp_us, comp_eng_ops ...) as ints."""
    device_text(bridge, '/bin/sh -c "/bin/cat /proc/gpu > %s"' % GPU_COPY)
    out = {}
    for line in device_text(bridge, "/bin/grep %scomp_ %s" % (GPU_PREFIX, GPU_COPY)).splitlines():
        parts = line.split()
        if len(parts) == 2 and parts[0].startswith(GPU_PREFIX) and parts[1].lstrip("-").isdigit():
            out[parts[0][len(GPU_PREFIX):]] = int(parts[1])
    return out


def thermal_max_c(bridge):
    """Hottest present zone of /proc/thermal in degrees C, or None when the file has no readable zone."""
    hottest = None
    for line in device_text(bridge, "/bin/cat /proc/thermal").splitlines():
        if line.startswith("zone ") and " present=1" in line:
            for token in line.split():
                if token.startswith(THERMAL_KEY):
                    try:
                        value = float(token[len(THERMAL_KEY):])
                    except ValueError:
                        continue
                    hottest = value if hottest is None else max(hottest, value)
    return hottest


def cpu_pct_avg(bridge):
    """Mean cpu_pct of the newest /proc/sysmon rows ('# tick cpu_pct ...'); None when there are no rows."""
    device_text(bridge, '/bin/sh -c "/bin/cat /proc/sysmon > %s"' % SYSMON_COPY)
    values = []
    for line in device_text(bridge, "/bin/tail -n %d %s" % (SYSMON_ROWS, SYSMON_COPY)).splitlines():
        parts = line.split()
        if parts and not line.startswith("#") and len(parts) > CPU_COLUMN and parts[CPU_COLUMN].isdigit():
            values.append(int(parts[CPU_COLUMN]))
    return sum(values) / len(values) if values else None


def snapshot(bridge):
    counters = read_gpu_counters(bridge)
    counters["temp_c"] = thermal_max_c(bridge)
    counters["cpu_pct"] = cpu_pct_avg(bridge)
    return counters


def delta(before, after):
    """Counter growth between two snapshots; temperature and CPU load are the later reading."""
    out = {key: after[key] - before.get(key, 0) for key in COUNTER_KEYS if key in after}
    out["temp_c"] = after.get("temp_c")
    out["cpu_pct"] = after.get("cpu_pct")
    return out
