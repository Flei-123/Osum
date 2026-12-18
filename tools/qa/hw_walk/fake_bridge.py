# SPDX-License-Identifier: GPL-2.0-only
"""In-memory stand-in for `Bridge` so the device-facing helpers can be exercised offline.

It knows exactly the console commands `gpu_trial.py` sends to edit the ESP boot config and refuses everything else, so a
new command in the helper fails the selftest until the fake learns it. The ESP is only readable while it is mounted and
unlocked, like on the device.
"""
import base64
import hashlib

from bridge import Reply

ESP = "/sysesp"
WLOCK = "/dev/wlock"


class FakeBridge:
    def __init__(self, files):
        self.files = dict(files)
        self.mounted = False
        self.unlocked = False
        self.log = []

    def reply(self, body="", code=0):
        return Reply(200, "done", "ende %d\n%s" % (code, body))

    def check_esp(self, path):
        assert not path.startswith(ESP + "/") or (self.mounted and self.unlocked), "ESP used while not mounted: " + path

    def sh(self, inner):
        if inner.startswith("echo ") and " > " in inner:
            text, target = inner[5:].split(" > ")
            if target == WLOCK:
                self.unlocked = text.startswith("unlock")
            else:
                self.check_esp(target)
                self.files[target] = text + "\n"
            return self.reply()
        raise AssertionError("fake bridge: unknown sh command " + inner)

    def run(self, command):
        self.log.append(command)
        if command.startswith('/bin/sh -c "') and command.endswith('"'):
            return self.sh(command[len('/bin/sh -c "'):-1])
        words = command.split()
        if words[:1] == ["/bin/mount"]:
            self.mounted = True
            return self.reply()
        if words[:1] == ["/bin/umount"]:
            self.mounted = False
            return self.reply()
        if words[:1] == ["/bin/cp"] and len(words) == 3:
            self.check_esp(words[1])
            self.check_esp(words[2])
            self.files[words[2]] = self.files[words[1]]
            return self.reply()
        if words[:1] == ["/bin/mv"] and len(words) == 3:
            self.check_esp(words[1])
            self.check_esp(words[2])
            self.files[words[2]] = self.files.pop(words[1])
            return self.reply()
        if words[:1] == ["/bin/shasum"] and len(words) == 2:
            self.check_esp(words[1])
            return self.reply("%s  %s\n" % (hashlib.sha256(self.files[words[1]].encode()).hexdigest(), words[1]))
        if words[:1] == ["/bin/rm"] and len(words) == 2:
            del self.files[words[1]]
            return self.reply()
        if words[:1] == ["/bin/wc"] and len(words) == 2:
            data = self.files[words[1]]
            return self.reply(" %d %d %d %s\n" % (data.count("\n"), len(data.split()), len(data.encode()), words[1]))
        if words[:1] == ["/bin/grep"] and len(words) == 3:
            self.check_esp(words[2])
            return self.reply("".join(l + "\n" for l in self.files[words[2]].split("\n") if words[1] in l))
        raise AssertionError("fake bridge: unknown command " + command)

    def read(self, path):
        self.check_esp(path)
        return self.reply(self.files[path])

    def job(self, kind, target="", value=""):
        assert kind == "write" and value.startswith("b64:"), "fake bridge: unknown job %s" % kind
        self.files[target] = base64.b64decode(value[4:]).decode()
        return self.reply()
