"""Host test of the push flow against an in-memory device."""

import hashlib
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import pushflow  # noqa: E402
import targets  # noqa: E402
from device import CHUNK_BYTES, BridgeDevice, DeviceError  # noqa: E402

APP = "/apps/settings.osp/start"
BIN = "/bin/settings"


class FakeDevice:
    """Understands exactly the shell lines the flow sends."""

    def __init__(self, dev_mode=True):
        self.files = {BIN: b"old-bin", APP: b"old-app"}
        self.tasks = {7: ("sleep", "start", APP), 8: ("sleep", "sh", "sh")}
        self.dev_mode, self.next_pid, self.crash_on = dev_mode, 100, None
        self.cwd, self.lines = "/", []

    def dev_mode_active(self):
        return self.dev_mode

    def make_dirs(self, path):
        pass

    def exists(self, path):
        return path in self.files

    def sha256(self, path):
        return hashlib.sha256(self.files[path]).hexdigest()

    def write(self, path, data):
        self.files[path] = data

    def processes(self):
        return [(pid, state, name) for pid, (state, name, _) in self.tasks.items()]

    def cmdline(self, pid):
        return self.tasks[pid][2]

    def sh(self, line):
        self.lines.append(line)
        words = line.split()
        if words[0] == "cd":
            folder = words[1]
            listed = words[words.index("cat") + 1:words.index(">")]
            self.files[folder + "/new"] = b"".join(self.files.pop("%s/%s" % (folder, part)) for part in listed)
        elif words[0] == "cp":
            self.files[words[2]] = self.files[words[1]]
            if "mv" in words:
                self.files[words[-1]] = self.files.pop(words[2])
        elif words[0] == "rm":
            del self.files[words[1]]
        elif words[0] == "kill":
            del self.tasks[int(words[1])]
        elif words[-1] == "&":
            if self.files[words[0]] != self.crash_on:
                self.tasks[self.next_pid] = ("sleep", "start", words[0])
                self.next_pid += 1
        return ""


def push(device, payload):
    pushflow.push(device, "settings", payload, log=lambda _: None, sleep=lambda _: None)


class PushTest(unittest.TestCase):
    def test_bundle_copy_is_a_target(self):
        self.assertEqual(targets.candidates("settings"), [BIN, APP])

    def test_push_replaces_every_copy_and_restarts_the_app_only(self):
        device = FakeDevice()
        payload = os.urandom(CHUNK_BYTES * 2 + 3)
        push(device, payload)
        self.assertEqual((device.files[BIN], device.files[APP]), (payload, payload))
        self.assertEqual(sorted(device.tasks), [8, 100])

    def test_rollback_returns_the_previous_version(self):
        device = FakeDevice()
        push(device, b"new")
        pushflow.rollback(device, "settings", log=lambda _: None, sleep=lambda _: None)
        self.assertEqual((device.files[BIN], device.files[APP]), (b"old-bin", b"old-app"))

    def test_a_build_that_dies_is_rolled_back(self):
        device = FakeDevice()
        device.crash_on = b"broken"
        with self.assertRaises(DeviceError):
            push(device, b"broken")
        self.assertEqual(device.files[APP], b"old-app")
        self.assertTrue(any(command == APP for _, _, command in device.tasks.values()))

    def test_without_developer_mode_nothing_changes(self):
        device = FakeDevice(dev_mode=False)
        with self.assertRaises(DeviceError):
            push(device, b"new")
        self.assertEqual((device.files[APP], device.lines), (b"old-app", []))

    def test_the_bridge_daemon_is_protected(self):
        with self.assertRaises(DeviceError):
            pushflow.push(FakeDevice(), "jarvisd", b"x")

    def test_damaged_upload_is_refused(self):
        device = FakeDevice()
        device.write = lambda path, data: device.files.__setitem__(path, data[:-1])
        with self.assertRaises(DeviceError):
            push(device, b"new")
        self.assertEqual(device.files[APP], b"old-app")

    def test_folders_are_made_level_by_level(self):
        made = []
        device = BridgeDevice(None)
        device.exists = lambda path: path == "/var"
        device.sh = made.append
        device.make_dirs("/var/devpush/calc")
        self.assertEqual(made, ["mkdir /var/devpush", "mkdir /var/devpush/calc"])

    def test_quotes_never_reach_the_device_shell(self):
        with self.assertRaises(DeviceError):
            BridgeDevice(None).sh('echo "x"')


if __name__ == "__main__":
    unittest.main()
