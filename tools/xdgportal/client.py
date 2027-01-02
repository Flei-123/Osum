#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Talks to portald the way GTK and Chromium do (GDBus) and prints one OK/FAIL line per check.

usage: client.py BUS_ADDRESS PICKER_LOG
"""
import os
import tempfile
import sys
import time

from gi.repository import Gio, GLib

DESKTOP = "org.freedesktop.portal.Desktop"
DESKTOP_PATH = "/org/freedesktop/portal/desktop"
TIMEOUT_MS = 5000


class Client:
    def __init__(self, address):
        flags = Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT | Gio.DBusConnectionFlags.MESSAGE_BUS_CONNECTION
        self.bus = Gio.DBusConnection.new_for_address_sync(address, flags, None, None)
        self.responses = {}
        self.bus.signal_subscribe(DESKTOP, "org.freedesktop.portal.Request", "Response", None, None,
                                  Gio.DBusSignalFlags.NONE, self.on_response)

    def on_response(self, _bus, _sender, path, _iface, _signal, parameters):
        self.responses[path] = parameters.unpack()

    def call(self, name, path, interface, member, args=None):
        reply = self.bus.call_sync(name, path, interface, member, args, None, Gio.DBusCallFlags.NONE, TIMEOUT_MS, None)
        return reply.unpack()

    def portal(self, interface, member, args):
        return self.call(DESKTOP, DESKTOP_PATH, "org.freedesktop.portal." + interface, member, args)

    def error_of(self, fn):
        try:
            fn()
        except GLib.Error as error:
            return Gio.DBusError.get_remote_error(error)
        return None

    def response(self, path):
        context = GLib.MainContext.default()
        deadline = GLib.get_monotonic_time() + TIMEOUT_MS * 1000
        while path not in self.responses and GLib.get_monotonic_time() < deadline:
            context.iteration(False)
        return self.responses.get(path)

    def request_path(self, token):
        return "%s/request/%s/%s" % (DESKTOP_PATH, self.bus.get_unique_name()[1:].replace(".", "_"), token)


failed = []


def check(ok, what, detail=""):
    print("  %s  %s%s" % ("OK  " if ok else "FAIL", what, "" if ok else " -- %s" % (detail,)))
    if not ok:
        failed.append(what)


def options(**values):
    return {key: value for key, value in values.items()}


def file_dialog(client, member, token, title, extra, picker_log):
    opts = {"handle_token": GLib.Variant("s", token)}
    opts.update(extra)
    handle = client.portal("FileChooser", member, GLib.Variant("(ssa{sv})", ("", title, opts)))[0]
    check(handle == client.request_path(token), member + ": handle is the predicted request path", handle)
    answer = client.response(handle)
    with open(picker_log, encoding="utf-8") as log:
        argv = log.read().splitlines()
    return answer, argv


def test_chooser(client, picker_log):
    version = client.call(DESKTOP, DESKTOP_PATH, "org.freedesktop.DBus.Properties", "Get",
                          GLib.Variant("(ss)", ("org.freedesktop.portal.FileChooser", "version")))[0]
    check(version >= 3, "FileChooser version is at least 3 (Chromium's minimum)", version)
    filters = GLib.Variant("a(sa(us))", [("Text", [(0, "*.txt"), (0, "*.md")])])
    answer, argv = file_dialog(client, "OpenFile", "t1", "Pick one", {"filters": filters}, picker_log)
    check(answer == (0, {"uris": ["file:///home/u/My%20File.txt"]}), "OpenFile returns the picked file as URI", answer)
    check(argv == ["--file-selection", "--title=Pick one", "--filename=/home/u/", "--file-filter=f | *.txt *.md"],
          "OpenFile drives the system picker with title, folder and filter", argv)
    name = {"current_name": GLib.Variant("s", "out.txt"), "current_folder": GLib.Variant("ay", b"/tmp\0")}
    answer, argv = file_dialog(client, "SaveFile", "t2", "Save", name, picker_log)
    check(answer is not None and answer[0] == 0, "SaveFile answers", answer)
    check(argv == ["--file-selection", "--title=Save", "--filename=/tmp/out.txt", "--save"],
          "SaveFile passes folder, name and --save", argv)
    answer, argv = file_dialog(client, "OpenFile", "t3", "cancel", {"directory": GLib.Variant("b", True)}, picker_log)
    check(answer == (1, {}), "a cancelled dialog answers response 1", answer)
    check("--directory" in argv, "directory=true asks the picker for a folder", argv)
    mime = GLib.Variant("a(sa(us))", [("Images", [(1, "image/png")])])
    _answer, argv = file_dialog(client, "OpenFile", "t4", "mime", {"filters": mime}, picker_log)
    check(not any(a.startswith("--file-filter") for a in argv), "a MIME filter shows every file", argv)


def wait_until(condition, seconds=5):
    deadline = time.monotonic() + seconds
    while not condition() and time.monotonic() < deadline:
        time.sleep(0.05)
    return condition()


def alive(pid):
    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        return False
    return True


def test_caller_gone(address, picker_log):
    caller = Client(address)
    caller.portal("FileChooser", "OpenFile", GLib.Variant("(ssa{sv})", ("", "hang", {})))
    pid_file = picker_log + ".pid"
    started = wait_until(lambda: os.path.exists(pid_file) and os.path.getsize(pid_file) > 0)
    check(started, "a dialog stays open while its caller lives")
    if started:
        with open(pid_file, encoding="utf-8") as handle:
            pid = int(handle.read())
        caller.bus.close_sync(None)
        check(wait_until(lambda: not alive(pid)), "the dialog of a caller that left the bus is closed", pid)


def test_notifications(client):
    name, path = "org.freedesktop.Notifications", "/org/freedesktop/Notifications"
    args = GLib.Variant("(susssasa{sv}i)", ("app", 0, "", "Hello", "World", [], {}, -1))
    first = client.call(name, path, name, "Notify", args)[0]
    second = client.call(name, path, name, "Notify", args)[0]
    check(first > 0 and second == first + 1, "Notify hands out ids", (first, second))
    check("body" in client.call(name, path, name, "GetCapabilities")[0], "capabilities name the body")
    check(client.call(name, path, name, "GetServerInformation")[0] == "OrientOS", "server is OrientOS")
    client.call(name, path, name, "CloseNotification", GLib.Variant("(u)", (first,)))
    check(True, "CloseNotification is accepted")


def test_portal_notification(client):
    note = {"title": GLib.Variant("s", "From GLib"), "body": GLib.Variant("s", "portal"),
            "priority": GLib.Variant("s", "normal")}
    client.portal("Notification", "AddNotification", GLib.Variant("(sa{sv})", ("id1", note)))
    client.portal("Notification", "RemoveNotification", GLib.Variant("(s)", ("id1",)))
    check(True, "the portal Notification interface is served")


def test_settings(client):
    everything = client.portal("Settings", "ReadAll", GLib.Variant("(as)", ([],)))[0]
    check("color-scheme" in everything.get("org.freedesktop.appearance", {}), "ReadAll has the colour scheme", everything)
    other = client.portal("Settings", "ReadAll", GLib.Variant("(as)", (["org.gnome.*"],)))[0]
    check(other == {}, "ReadAll filters by namespace", other)
    key = GLib.Variant("(ss)", ("org.freedesktop.appearance", "color-scheme"))
    check(client.portal("Settings", "ReadOne", key)[0] in (0, 1, 2), "ReadOne answers")
    check(client.portal("Settings", "Read", key)[0] in (0, 1, 2), "Read answers")


def test_errors(client):
    unknown = client.error_of(lambda: client.portal("FileChooser", "SaveFiles", GLib.Variant("(ssa{sv})", ("", "", {}))))
    check(unknown == "org.freedesktop.DBus.Error.UnknownMethod", "an unserved method is refused", unknown)
    bad = client.error_of(lambda: client.portal("FileChooser", "OpenFile", GLib.Variant("(s)", ("x",))))
    check(bad == "org.freedesktop.portal.Error.InvalidArgs", "wrong arguments are refused", bad)
    nothing = client.error_of(lambda: client.portal("OpenURI", "OpenURI",
                                                    GLib.Variant("(ssa{sv})", ("", "zzz://x", {}))))
    check(nothing == "org.freedesktop.portal.Error.NotFound", "a URI without handler is refused", nothing)


def test_open_file(client):
    """GLib passes local files as descriptors; the portal has to take them and answer with a request handle."""
    with tempfile.NamedTemporaryFile(suffix=".exe") as handle:
        fds = Gio.UnixFDList.new()
        index = fds.append(handle.fileno())
        answer = client.bus.call_with_unix_fd_list_sync(
            "org.freedesktop.portal.Desktop", "/org/freedesktop/portal/desktop", "org.freedesktop.portal.OpenURI",
            "OpenFile", GLib.Variant("(sha{sv})", ("", index, {})), None, Gio.DBusCallFlags.NONE, 5000, fds, None)
    check(answer[0].unpack()[0].startswith("/org/freedesktop/portal/desktop/request/"),
          "OpenFile takes a descriptor and returns a request", answer)


def main():
    client = Client(sys.argv[1])
    test_chooser(client, sys.argv[2])
    test_caller_gone(sys.argv[1], sys.argv[2])
    test_notifications(client)
    test_portal_notification(client)
    test_settings(client)
    test_errors(client)
    test_open_file(client)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
