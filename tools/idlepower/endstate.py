import glob
import os
import subprocess
import sys
import time

QEMU_ARGS = ["-accel", "kvm", "-machine", "q35", "-cpu", "Skylake-Client", "-m", "1024", "-display", "none", "-no-reboot"]


def thread_ticks(pid):
    out = {}
    for task in glob.glob("/proc/%d/task/*" % pid):
        try:
            fields = open(task + "/stat").read().rsplit(")", 1)[1].split()
            out[task] = int(fields[11]) + int(fields[12])
        except OSError:
            pass
    return out


def main():
    kernel, serial, smp, words, settle, window = sys.argv[1:7]
    cmd = ["qemu-system-x86_64"] + QEMU_ARGS + ["-smp", smp, "-kernel", kernel, "-append", "osum " + words,
                                                "-serial", "file:" + serial]
    proc = subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    try:
        time.sleep(float(settle))
        before = thread_ticks(proc.pid)
        started = time.time()
        time.sleep(float(window))
        after = thread_ticks(proc.pid)
        elapsed = time.time() - started
    finally:
        proc.kill()
        proc.wait()
    hz = os.sysconf("SC_CLK_TCK")
    total = sum(100.0 * (after[t] - before[t]) / hz / elapsed for t in after if t in before)
    print("%.1f" % (total / int(smp)))


main()
