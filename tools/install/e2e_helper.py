#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Small helpers for tools/install/e2e.sh (QEMU monitor typing, osboot.cfg edits, kernel commit patch)."""
import re
import socket
import sys
import time


KEY_MAP = {
    "-": "minus",
    "=": "equal",
    ".": "dot",
    "/": "slash",
    " ": "spc",
    "\n": "ret",
}


def send_keys(sock_path, text, delay=0.12):
    """Type ASCII text + Return into a QEMU monitor UNIX socket."""
    s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    s.settimeout(5.0)
    s.connect(sock_path)
    time.sleep(0.2)
    for ch in text:
        key = KEY_MAP.get(ch, ch)
        s.sendall(("sendkey %s\n" % key).encode("ascii"))
        time.sleep(delay)
    s.sendall(b"sendkey ret\n")
    time.sleep(0.3)
    s.close()


def quit_qemu(sock_path):
    """Send quit over a QEMU monitor UNIX socket (best effort)."""
    try:
        s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        s.settimeout(3.0)
        s.connect(sock_path)
        s.sendall(b"quit\n")
        time.sleep(0.2)
        s.close()
    except OSError:
        pass


def patch_first_cmdline(cfg_in, cfg_out, new_cmdline):
    """Replace the first entry's cmdline in osboot.cfg and force timeout 0 / default 1."""
    lines = open(cfg_in, encoding="latin1").read().splitlines()
    out = []
    replaced = False
    for line in lines:
        if line.startswith("timeout "):
            out.append("timeout 0")
        elif line.startswith("default "):
            out.append("default 1")
        elif not replaced and line.startswith("cmdline "):
            out.append("cmdline " + new_cmdline)
            replaced = True
        else:
            out.append(line)
    if not replaced:
        raise RuntimeError("no cmdline line in " + cfg_in)
    open(cfg_out, "w", encoding="latin1").write("\n".join(out) + "\n")


def patch_all_scripts(cfg_in, cfg_out, script):
    """Swap script=... on every cmdline in osboot.cfg while keeping default/entries intact."""
    text = open(cfg_in, encoding="latin1").read()
    text = re.sub(r"script=.*", lambda _: "script=" + script, text)
    open(cfg_out, "w", encoding="latin1").write(text)


def patch_kernel_commit(src_path, dst_path, new_hash):
    """Patch the 7-hex-char commit marker in an osum.mb binary so slot B is observable."""
    if len(new_hash) != 7:
        raise ValueError("commit hash must be 7 chars")
    data = open(src_path, "rb").read()
    m = re.search(rb"osum ([0-9a-f]{7})[+0-9a-f]", data)
    if not m:
        raise RuntimeError("no 'osum <commit>' string found in " + src_path)
    patched = data[: m.start(1)] + new_hash.encode("ascii") + data[m.end(1) :]
    open(dst_path, "wb").write(patched)


def main():
    cmd = sys.argv[1]
    if cmd == "send-keys":
        send_keys(sys.argv[2], sys.argv[3])
    elif cmd == "quit":
        quit_qemu(sys.argv[2])
    elif cmd == "first-cmdline":
        patch_first_cmdline(sys.argv[2], sys.argv[3], sys.argv[4])
    elif cmd == "swap-script":
        patch_all_scripts(sys.argv[2], sys.argv[3], sys.argv[4])
    elif cmd == "patch-kernel":
        patch_kernel_commit(sys.argv[2], sys.argv[3], sys.argv[4])
    else:
        raise SystemExit("unknown command: " + cmd)


if __name__ == "__main__":
    main()
