import os
import time

CLOCK_TICKS = os.sysconf("SC_CLK_TCK")


def read_cpu_ticks(pid):
    ticks = {}
    for tid in os.listdir(f"/proc/{pid}/task"):
        with open(f"/proc/{pid}/task/{tid}/comm") as comm_file:
            name = comm_file.read().strip()
        with open(f"/proc/{pid}/task/{tid}/stat") as stat_file:
            fields = stat_file.read().rsplit(")", 1)[1].split()
        ticks[name] = int(fields[11]) + int(fields[12])
    return ticks


def read_host_ticks():
    with open("/proc/stat") as stat_file:
        fields = [int(value) for value in stat_file.readline().split()[1:]]
    idle = fields[3] + fields[4]
    return sum(fields), idle


def read_rss_mib(pid):
    with open(f"/proc/{pid}/status") as status_file:
        for line in status_file:
            if line.startswith("VmRSS:"):
                return int(line.split()[1]) // 1024
    return 0


def read_loadavg():
    with open("/proc/loadavg") as load_file:
        return float(load_file.read().split()[0])


def sample_idle(pid, seconds):
    before = read_cpu_ticks(pid)
    host_before = read_host_ticks()
    time.sleep(seconds)
    after = read_cpu_ticks(pid)
    host_after = read_host_ticks()
    vcpu = {name: round((after[name] - before.get(name, 0)) / CLOCK_TICKS / seconds * 100, 1)
            for name in after if name.startswith("CPU ")}
    host_total = host_after[0] - host_before[0]
    host_busy = round(100 * (1 - (host_after[1] - host_before[1]) / host_total), 1) if host_total else 0.0
    return {"vcpu_cpu_pct": vcpu, "vcpu_cpu_pct_sum": round(sum(vcpu.values()), 1),
            "host_busy_pct": host_busy, "host_load1": read_loadavg(), "qemu_rss_mib": read_rss_mib(pid)}
