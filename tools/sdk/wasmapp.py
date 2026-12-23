# SPDX-License-Identifier: GPL-2.0-only
"""WASM apps for `osdk`: one fUi source -> one .wasm that runs in a browser page and on OrientOS (/bin/wasmhost).

Needs only a Firn checkout (FIRN_REPO or --firn): the compiler `firnc`, `lib/`, the browser loader `demos/webdemo/firn.js`
and the app ABI list `tools/wasm/app_abi_imports.txt`. No OrientOS image, no QEMU: that is the point.
"""
import hashlib
import http.server
import json
import os
import re
import shutil
import socketserver
import subprocess
import sys
import threading
import time

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
EXE = ".exe" if os.name == "nt" else ""
POLL_SECONDS = 0.4
# First kernel app ABI (kernel/lib/version.fi) that ships /bin/wasmhost and hosts WASM packages in `opk`. Stamped
# into every WASM package so an older system refuses it instead of installing an app that cannot start.
WASM_MIN_ABI = 2
# Rights of a wasm bundle that wasmhost knows (kernel/user/wasmhost/wh_manifest.fi apply_perm); the osdk "implicit"
# service rights (files.open, dialog, ...) need no entry there.
WASMHOST_PERMS = ("storage", "net", "clipboard.read", "clipboard.write", "gpu")
RELOAD_SNIPPET = (
    "<script>(function(){var v=null;setInterval(function(){fetch('/__version',{cache:'no-store'})"
    ".then(function(r){return r.text()}).then(function(t){if(v===null){v=t}else if(t!==v){location.reload()}})"
    ".catch(function(){})},500)})()</script>"
)


class Toolchain:
    """Paths into a Firn checkout; `find` explains what is missing instead of failing later."""

    def __init__(self, home):
        self.home = home
        self.firnc = os.path.join(home, "compiler", "target", "release", "firnc" + EXE)
        self.lib = os.path.join(home, "lib")
        self.loader = os.path.join(home, "demos", "webdemo", "firn.js")
        self.font = os.path.join(home, "demos", "webdemo", "DejaVuSans.ttf")
        self.abi_list = os.path.join(home, "tools", "wasm", "app_abi_imports.txt")

    @staticmethod
    def find(explicit):
        home = explicit or os.environ.get("FIRN_REPO")
        if not home:
            raise SystemExit("osdk: no Firn found; clone https://github.com/Flei-123/Firn, build it (cargo build --release "
                             "in compiler/) and set FIRN_REPO or pass --firn <dir>")
        tc = Toolchain(os.path.abspath(home))
        for label, path in (("compiler", tc.firnc), ("lib", tc.lib), ("browser loader", tc.loader),
                            ("app ABI list", tc.abi_list)):
            if not os.path.exists(path):
                raise SystemExit("osdk: Firn checkout %s has no %s (%s); update it (git pull) and rebuild" % (home, label, path))
        return tc

    def compile(self, source, out_wasm):
        env = dict(os.environ, FIRNLIB=self.lib)
        p = subprocess.run([self.firnc, "--target=wasm32-browser", "-o", out_wasm, source],
                           env=env, capture_output=True, text=True)
        return p.returncode == 0, (p.stdout + p.stderr).strip()


def wasm_imports(path):
    """`module.name` of every function import of a .wasm (binary section 2), no wabt needed."""
    data = open(path, "rb").read()
    pos = 8

    def uleb():
        nonlocal pos
        value = shift = 0
        while True:
            byte = data[pos]
            pos += 1
            value |= (byte & 0x7F) << shift
            if not byte & 0x80:
                return value
            shift += 7

    def name():
        nonlocal pos
        n = uleb()
        s = data[pos:pos + n].decode()
        pos += n
        return s

    found = []
    while pos < len(data):
        section = data[pos]
        pos += 1
        size = uleb()
        end = pos + size
        if section == 2:
            for _ in range(uleb()):
                module, field, kind = name(), name(), data[pos]
                pos += 1
                if kind == 0:
                    uleb()
                    found.append("%s.%s" % (module, field))
                elif kind == 1:
                    pos += 1
                    flags = data[pos]
                    pos += 1
                    uleb()
                    if flags & 1:
                        uleb()
                elif kind == 2:
                    flags = data[pos]
                    pos += 1
                    uleb()
                    if flags & 1:
                        uleb()
                else:
                    pos += 2
        pos = end
    return found


def abi_violations(wasm, abi_list):
    """Imports of the app that are not in the app ABI (every host must provide the listed ones)."""
    allowed = set()
    for line in open(abi_list, encoding="utf-8"):
        parts = line.split()
        if len(parts) == 2 and not line.startswith("#"):
            allowed.add(parts[1])
    return sorted(set(wasm_imports(wasm)) - allowed)


def project_info(project):
    return project_info_file(os.path.join(project, "INFO"))


def project_info_file(path):
    """`key=value` lines of an INFO-style file."""
    fields = {}
    for line in open(path, encoding="utf-8"):
        if "=" in line and not line.startswith("#"):
            key, value = line.rstrip("\n").split("=", 1)
            fields[key.strip()] = value.strip()
    return fields


def is_wasm_project(project):
    info = os.path.join(project, "INFO")
    return os.path.isfile(info) and project_info(project).get("outputs") == "web"


def entry_of(project):
    fields = project_info(project)
    return fields.get("web.entry") or fields["id"].rsplit(".", 1)[-1] + ".wasm"


def build_wasm(project, tc, out_wasm):
    ok, log = tc.compile(os.path.join(project, "src", "main.fi"), out_wasm)
    if not ok:
        print(log)
        print("osdk: firnc failed")
        return False
    bad = abi_violations(out_wasm, tc.abi_list)
    if bad:
        print("osdk: the app imports %s, which is not part of the app ABI (%s); OrientOS and browsers would refuse it"
              % (", ".join(bad), tc.abi_list))
        return False
    return True


def bundle_info(project, fields):
    """INFO of the installed bundle: confined to its data folder, only rights wasmhost knows."""
    lines = [l.rstrip("\n") for l in open(os.path.join(project, "INFO"), encoding="utf-8")]
    perms = [p for p in fields.get("perm", "").split(",") if p.strip() in WASMHOST_PERMS]
    out = []
    for l in lines:
        if l.startswith("perm="):
            l = "perm=" + ",".join(perms)
        out.append(l)
    out = [l for l in out if not l.startswith("abi=")]
    for key, default in (("net", "real" if "net" in perms else "none"), ("sandbox", "files"), ("abi", str(WASM_MIN_ABI))):
        if key not in fields:
            out.append("%s=%s" % (key, default))
    return "\n".join(out) + "\n"


def write_symbol(project, bundle):
    """The launcher reads `symbol` (rastered pictures), never the SVG: render it here as the image build does."""
    svg = os.path.join(project, "symbol.svg")
    if not os.path.isfile(svg):
        print("osdk: %s has no symbol.svg (the app icon)" % project)
        return False
    sys.path.insert(0, os.path.join(ROOT, "tools", "svg"))
    import mkapps
    with open(os.path.join(bundle, "symbol"), "wb") as f:
        f.write(mkapps.symbol_file(svg))
    shutil.copyfile(svg, os.path.join(bundle, "symbol.svg"))
    return True


def build_bundle(project, out, tc):
    """Writes <out>/apps/<short>.osp (INFO, app.wasm, symbol) and a signed dev .opk in <out>/feed. No `start`
    entry: the package manager links it to the system's wasmhost on install."""
    fields = project_info(project)
    short = fields["id"].rsplit(".", 1)[-1]
    bundle = os.path.join(out, "apps", short + ".osp")
    os.makedirs(bundle, exist_ok=True)
    if not build_wasm(project, tc, os.path.join(bundle, "app.wasm")):
        return None
    open(os.path.join(bundle, "INFO"), "w", encoding="utf-8").write(bundle_info(project, fields))
    if not write_symbol(project, bundle):
        return None
    seed = os.path.join(out, "dev.seed")
    feed = os.path.join(out, "feed")
    os.makedirs(feed, exist_ok=True)
    pkg = [sys.executable, os.path.join(ROOT, "tools", "pkg", "pkg.py")]
    steps = []
    if not os.path.exists(seed):
        steps.append(pkg + ["keygen", seed])
    steps.append(pkg + ["convert", "bundle", bundle, "--feed", feed, "--seed", seed])
    for step in steps:
        p = subprocess.run(step, capture_output=True, text=True)
        if p.returncode:
            print(p.stdout + p.stderr)
            print("osdk: packaging failed (%s)" % step[2])
            return None
    return p.stdout.strip().splitlines()[-1]


def publish_draft(project, out, tc, opk):
    """Everything a store review needs, written next to the package. Uploads nothing, signs with no store key."""
    fields = project_info(project)
    wasm = os.path.join(out, "apps", fields["id"].rsplit(".", 1)[-1] + ".osp", "app.wasm")
    draft = {
        "status": "draft: not published, not signed by the store",
        "id": fields["id"], "version": fields.get("version"), "author": fields.get("author"),
        "package": os.path.basename(opk),
        "package_sha256": hashlib.sha256(open(opk, "rb").read()).hexdigest(),
        "wasm_sha256": hashlib.sha256(open(wasm, "rb").read()).hexdigest(),
        "imports": sorted(set(wasm_imports(wasm))),
        "app_abi_checked": True,
        "permissions": [p for p in fields.get("perm", "").split(",") if p in WASMHOST_PERMS],
        "next": "send package + this file to the store reviewers; the store signs after review (docs/APP-DEV-QUICKSTART.md)",
    }
    path = os.path.join(out, "publish-draft.json")
    open(path, "w", encoding="utf-8").write(json.dumps(draft, indent=1) + "\n")
    return path


def make_page(tc, serve_dir, entry, size):
    """The browser page of `osdk run --web`: the loader of the Firn repo, the app, reload on change."""
    shutil.copyfile(tc.loader, os.path.join(serve_dir, "firn.js"))
    shutil.copyfile(tc.font, os.path.join(serve_dir, "DejaVuSans.ttf"))
    html = ("<!doctype html><html><head><meta charset=utf-8><title>osdk preview</title><style>html,body{margin:0;"
            "background:#f4f4f6}canvas{display:block;outline:none;touch-action:none}</style></head><body>"
            "<canvas id=firn tabindex=0></canvas><script src=firn.js></script>%s</body></html>" % RELOAD_SNIPPET)
    open(os.path.join(serve_dir, "index.html"), "w", encoding="utf-8").write(html)
    return "/?wasm=%s&w=%d&h=%d" % (entry, size[0], size[1])


def sources_stamp(project):
    stamp = 0
    for base, _, names in os.walk(os.path.join(project, "src")):
        for n in names:
            stamp = max(stamp, os.stat(os.path.join(base, n)).st_mtime_ns)
    return stamp


def run_web(project, tc, port, size, once=False):
    sys.stdout.reconfigure(line_buffering=True)
    serve_dir = os.path.join(project, ".osdk", "web")
    os.makedirs(serve_dir, exist_ok=True)
    entry = entry_of(project)
    state = {"version": "0"}

    def rebuild():
        if build_wasm(project, tc, os.path.join(serve_dir, entry)):
            state["version"] = str(time.time_ns())
            print("osdk: built %s" % entry)

    class Handler(http.server.SimpleHTTPRequestHandler):
        def __init__(self, *a, **k):
            super().__init__(*a, directory=serve_dir, **k)

        def do_GET(self):
            if self.path == "/__version":
                body = state["version"].encode()
                self.send_response(200)
                self.send_header("Content-Type", "text/plain")
                self.send_header("Cache-Control", "no-store")
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)
                return
            super().do_GET()

        def log_message(self, *_):
            pass

    rebuild()
    url = "http://localhost:%d%s" % (port, make_page(tc, serve_dir, entry, size))
    server = socketserver.ThreadingTCPServer(("127.0.0.1", port), Handler)
    server.daemon_threads = True
    threading.Thread(target=server.serve_forever, daemon=True).start()
    print("osdk: preview at %s (saving src/*.fi rebuilds and reloads; Ctrl-C stops)" % url)
    if once:
        return server, url
    seen = sources_stamp(project)
    try:
        while True:
            time.sleep(POLL_SECONDS)
            now = sources_stamp(project)
            if now != seen:
                seen = now
                rebuild()
    except KeyboardInterrupt:
        server.shutdown()
    return None, url
