#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
import os
import re
import subprocess
import sys
import time

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
ODBC = os.path.join(ROOT, "tools", "odbc", "odbc.py")
QEMU_SH = os.path.join(ROOT, "tools", "odbc", "qemu.sh")
TOKEN = os.environ.get("ODB_TOKEN_FILE", "/root/abbilder/odb.token")
PASSWORD = "startkennwort"
# hd: the 1024x768 layout at 200 % (windows fit the screen, unlike small where a 900 px window is 1800 px wide)
SIZE_WORDS = {"small": "uiscale=2", "mid": "", "large": "fbres=1920x1080", "hd": "fbres=2048x1536 uiscale=2"}
NODE = re.compile(r'^node\.(\d+)=(\w+) win(\d+) (-?\d+),(-?\d+) (\d+)x(\d+) (\S*) "(.*?)"(?: .*)?$')
WINDOW_POLLS = 12
MIN_PAGE_NODES = 8
APP_SETTLE_S = 8
STOP_TRIES = 10
STABLE_TRIES = 4
APPS = (("explorer", "/bin/explorer"), ("store", "/bin/store"), ("settings", "/bin/settings"),
        ("taskmgr", "/bin/taskmgr"), ("disks", "/bin/disks"))
# Optional apps (`all` on the command line): one tree and one screenshot each.
MORE_APPS = (("calc", "/bin/calc"), ("nedit", "/bin/nedit"),
             ("pdfview", "/bin/pdfview"), ("viewer", "/bin/viewer"), ("snipt", "/bin/snipt"), ("camera", "/bin/camera"),
             ("welcome", "/bin/welcome"), ("vaultui", "/bin/vaultui"), ("launcher", "/bin/launcher"), ("charmap", "/bin/charmap"),
             ("devmgr", "/bin/devmgr"), ("cliphist", "/bin/cliphist"), ("trashbin", "/bin/trashbin"), ("runbox", "/bin/runbox"), ("freunde", "/bin/freunde"), ("netview", "/bin/netview"))
SHOT_DIR = os.environ.get("FUILAYOUT_SHOTS", "")
# Comma list of settings route prefixes (after settings://); the task table of a test image fills up
# after a few dozen pages, so long runs are split into several boots.
ROUTE_FILTER = [r for r in os.environ.get("FUILAYOUT_ROUTES", "").split(",") if r]


class Vm:
    def __init__(self, workdir):
        self.dir = workdir
        self.port = "unix:%s/odb.sock" % workdir

    def odbc(self, *args, timeout=90, retries=4):
        cmd = ["python3", "-I", ODBC, "--port", self.port, "--token-file", TOKEN] + list(args)
        for _ in range(retries):
            r = subprocess.run(cmd, capture_output=True, text=True, errors="replace", timeout=timeout)
            if r.returncode == 0:
                return r.stdout
            if "EAUTH" not in r.stderr:
                return ""
            time.sleep(1)
        return ""

    def act(self, *args):
        return self.odbc("exec", "act call " + " ".join(args))


def patch_cmdline(image, extra):
    if not extra:
        return
    esp = "%s@@%d" % (image, 2048 * 512)
    conf = image + ".conf"
    subprocess.run(["mcopy", "-n", "-i", esp, "::osboot.cfg", conf], check=True)
    text = open(conf).read().replace("cmdline ", "cmdline " + extra + " ", 1)
    open(conf, "w").write(text)
    subprocess.run(["mcopy", "-o", "-i", esp, conf, "::osboot.cfg"], check=True)
    os.unlink(conf)


def boot(image, workdir, size):
    os.makedirs(workdir, exist_ok=True)
    disk = os.path.join(workdir, "disk.img")
    subprocess.run(["cp", "--reflink=auto", image, disk], check=True)
    patch_cmdline(disk, SIZE_WORDS[size])
    env = dict(os.environ, QEMU_DRIVE="ahci")
    subprocess.run(["bash", QEMU_SH, "start", disk, workdir, "2", "1536"], check=True, env=env, capture_output=True)
    vm = Vm(workdir)
    vm.odbc("wait", "120", timeout=150)
    return vm


def login(vm):
    for _ in range(8):
        if re.search(r"\bdesktop\b", vm.odbc("ps")) and not re.search(r"\bglogin\b", vm.odbc("ps")):
            return True
        vm.odbc("input", "key", "a", "--mods", "ctrl")
        vm.odbc("input", "text", PASSWORD)
        time.sleep(1)
        vm.odbc("input", "key", "Enter")
        time.sleep(8)
    return False


def parse_nodes(text):
    nodes = []
    for line in text.splitlines():
        m = NODE.match(line)
        if m:
            g = m.groups()
            nodes.append({"role": g[1], "win": int(g[2]), "x": int(g[3]), "y": int(g[4]), "w": int(g[5]), "h": int(g[6]),
                          "state": g[7], "name": g[8]})
    return nodes


def layout_key(nodes):
    return [(n["role"], n["win"], n["x"], n["y"], n["w"], n["h"]) for n in nodes]


def dump_tree(vm, *filters):
    previous = walk_tree(vm, *filters)
    for _ in range(STABLE_TRIES):
        current = walk_tree(vm, *filters)
        if layout_key(current) == layout_key(previous):
            return current
        previous = current
    return previous


def walk_tree(vm, *filters):
    out = []
    start = 0
    while True:
        text = vm.act("a11y.tree", *filters, "from=%d" % start)
        out.extend(parse_nodes(text))
        m = re.search(r"^more_from=(\d+)", text, re.M)
        if not m or int(m.group(1)) <= start:
            return out
        start = int(m.group(1))


def window_ids(nodes):
    return {n["win"] for n in nodes if n["role"] == "window"}


def save(path, size, app, page, nodes, wins):
    with open(path, "w") as f:
        f.write("# size=%s app=%s page=%s\n" % (size, app, page))
        for n in nodes:
            if n["win"] in wins:
                f.write('%s win%d %d,%d %dx%d %s "%s"\n' % (n["role"], n["win"], n["x"], n["y"], n["w"], n["h"], n["state"] or "-", n["name"]))


def snap(vm, size, name):
    if SHOT_DIR:
        os.makedirs(SHOT_DIR, exist_ok=True)
        vm.odbc("shot", os.path.join(SHOT_DIR, "%s-%s.png" % (name, size)), "--format", "png", "--scale", "100")


def slug(text):
    return re.sub(r"[^A-Za-z0-9]+", "-", text).strip("-")[:40] or "x"


def route_uris():
    path = os.path.join(ROOT, "kernel", "user", "settings.d", "settings.routes")
    uris = []
    for line in open(path, encoding="utf-8"):
        m = re.match(r"route (settings://\S+) ", line)
        if m:
            uris.append(m.group(1))
    if ROUTE_FILTER:
        uris = [u for u in uris if any(u[len("settings://"):].startswith(r) for r in ROUTE_FILTER)]
    return uris


def pids_of(vm, name):
    pids = []
    for line in vm.odbc("ps").splitlines():
        cols = line.split("\t")
        if len(cols) >= 5 and cols[4].strip() == name:
            pids.append(cols[0])
    return pids


def stop_app(vm, name):
    for _ in range(STOP_TRIES):
        pids = pids_of(vm, name)
        if not pids:
            return
        vm.odbc("exec", "kill " + " ".join(pids))
        time.sleep(0.5)


def wait_window(vm, title):
    last = []
    for _ in range(WINDOW_POLLS):
        nodes = dump_tree(vm, "window=" + title)
        has_window = any(n["role"] == "window" and title in n["name"] for n in nodes)
        if has_window and len(nodes) > MIN_PAGE_NODES:
            return nodes
        if has_window:
            last = nodes
        time.sleep(1)
    return last


def collect_settings(vm, outdir, size):
    for uri in route_uris():
        vm.odbc("exec", "/bin/settings target=%s &" % uri)
        nodes = wait_window(vm, "Einstellungen")
        if nodes:
            save(os.path.join(outdir, "settings-%s.tree" % slug(uri[len("settings://"):])), size, "settings", uri, nodes, window_ids(nodes))
            snap(vm, size, "settings-" + slug(uri[len("settings://"):]))
        else:
            print("fuilayout: no settings window for %s at %s" % (uri, size), flush=True)
        stop_app(vm, "settings")


def collect_app(vm, outdir, size, app, binary):
    before = window_ids(dump_tree(vm))
    vm.odbc("exec", binary + " &")
    time.sleep(APP_SETTLE_S)
    nodes = dump_tree(vm)
    wins = window_ids(nodes) - before
    if wins:
        save(os.path.join(outdir, "%s.tree" % app), size, app, "main", nodes, wins)
        snap(vm, size, app)
    else:
        print("fuilayout: no window for %s at %s" % (app, size), flush=True)
    stop_app(vm, app)


def main():
    image, outdir, size = sys.argv[1], sys.argv[2], sys.argv[3]
    only = sys.argv[4].split(",") if len(sys.argv) > 4 else [a for a, _ in APPS]
    apps = APPS + MORE_APPS
    if "all" in only:
        only = [a for a, _ in MORE_APPS] + [a for a in only if a != "all"]
    trees = os.path.join(outdir, size)
    os.makedirs(trees, exist_ok=True)
    vm = boot(image, os.path.join(outdir, "vm-" + size), size)
    try:
        if not login(vm):
            print("fuilayout: login failed at %s" % size, flush=True)
            return 1
        for app, binary in apps:
            if app not in only:
                continue
            if app == "settings":
                collect_settings(vm, trees, size)
            else:
                collect_app(vm, trees, size, app, binary)
    finally:
        subprocess.run(["bash", QEMU_SH, "stop", vm.dir], capture_output=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
