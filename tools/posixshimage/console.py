# SPDX-License-Identifier: GPL-2.0-only
"""console.py <stick image> <work dir> <command>... -- boots the console entry and types the commands.

The transcript goes to <work dir>/console.txt.
"""
import os
import select
import subprocess
import sys
import time

PARTITION_OFFSET = 2048 * 512


def main():
    image, work, commands = sys.argv[1], sys.argv[2], sys.argv[3:]
    config = "%s@@%d" % (image, PARTITION_OFFSET)
    subprocess.run(["mcopy", "-o", "-i", config, "::/osboot.cfg", work + "/l.orig"], check=True)
    subprocess.run([sys.executable, "-I", "tools/usbimg/oneentry.py", work + "/l.orig", work + "/l.cfg", "Command line"],
                   check=True)
    subprocess.run(["mcopy", "-o", "-i", config, work + "/l.cfg", "::/osboot.cfg"], check=True)
    accel = ["-accel", "kvm", "-cpu", "host"] if os.access("/dev/kvm", os.W_OK) else []
    qemu = subprocess.Popen(
        ["qemu-system-x86_64"] + accel + ["-m", "1024", "-drive", "file=%s,format=raw,if=none,id=s" % image,
         "-device", "ide-hd,drive=s", "-serial", "stdio", "-display", "none", "-monitor", "none", "-no-reboot"],
        stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    seen = bytearray()

    def read_for(seconds, stop=None):
        end = time.time() + seconds
        while time.time() < end:
            if select.select([qemu.stdout], [], [], 0.2)[0]:
                chunk = os.read(qemu.stdout.fileno(), 65536)
                if not chunk:
                    return
                seen.extend(chunk)
            if stop and stop in seen[-4000:]:
                return

    with open(work + "/console.txt", "wb") as transcript:
        read_for(40, b"osum$")
        for command in commands:
            start = len(seen)
            qemu.stdin.write((command + "\n").encode())
            qemu.stdin.flush()
            slow = "t_proc" in command
            read_for(45 if slow else 8, b"@@DONE" if slow else None)
            transcript.write(("$ %s\n" % command).encode() + seen[start:] + b"\n")
    qemu.kill()


if __name__ == "__main__":
    main()
