"""The few things `push` needs from a running OrientOS device, over the JARVIS bridge."""

import base64

# The bridge keeps 1.5 million characters of a job value; base64 grows the data by a third.
CHUNK_BYTES = 1024 * 1024


class DeviceError(Exception):
    pass


class BridgeDevice:
    def __init__(self, bridge):
        self.bridge = bridge

    def sh(self, script, timeout=90):
        """Runs a shell line on the device and returns its output. Raises on a non-zero exit."""
        # WHY: jarvisd groups words with double quotes (dev mode only) and knows no escaping.
        if '"' in script:
            raise DeviceError("double quote in device command: " + script)
        reply = self.bridge.job("run", '/bin/sh -c "%s"' % script, timeout=timeout)
        if reply.exit_code != 0:
            raise DeviceError("device command failed (%s): %s\n%s" % (reply.job_status or reply.http, script, reply.text[:400]))
        return reply.body

    def write(self, path, data):
        reply = self.bridge.job("write", path, "b64:" + base64.b64encode(data).decode(), timeout=180)
        if reply.job_status != "ok":
            raise DeviceError("cannot write %s: %s" % (path, reply.text[:200]))

    def dev_mode_active(self):
        return "Dev mode: ACTIVE" in self.sh("jarvisctl dev")

    def make_dirs(self, path):
        # WHY: the device `mkdir` has no -p and would create a folder of that name.
        parts = path.strip("/").split("/")
        for depth in range(1, len(parts) + 1):
            level = "/" + "/".join(parts[:depth])
            if not self.exists(level):
                self.sh("mkdir " + level)

    def exists(self, path):
        return self.sh("ls -l %s >/dev/null 2>&1 && echo yes || echo no" % path).strip() == "yes"

    def sha256(self, path):
        return self.sh("shasum " + path).split()[0]

    def processes(self):
        """(pid, state, name) of every task `ps -a` lists."""
        rows = []
        for line in self.sh("ps -a").splitlines():
            fields = line.split()
            if len(fields) >= 8 and fields[0].isdigit():
                rows.append((int(fields[0]), fields[2], fields[-1]))
        return rows

    def cmdline(self, pid):
        return self.sh("cat /proc/%d/cmdline" % pid).replace("\0", " ").strip()
