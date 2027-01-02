#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Store packages of web apps: a bundle that only names a page; /bin/webapp shows it with the system's Firefox."""

import argparse
import os
import shutil
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "linuxapps", "lxstore"))
import mkpkgs as store
import opkpfad
import opkstart

REGISTRY = os.path.join(HERE, "apps.tsv")
COLUMNS = ("name", "title", "summary", "category", "icon", "keys", "url")
# The store installs the browser together with the first web app.
NEEDS = ["firefox"]


def read_apps(path=REGISTRY):
    apps = store.read_registry(path, COLUMNS)
    for app in apps:
        # The same rule as the launcher (webapp.fi), so a bad entry fails here and not on the device.
        if not app["url"].startswith("https://") or not all(33 <= ord(c) <= 126 for c in app["url"]):
            raise SystemExit("webapps: %s has no plain https:// address" % app["name"])
    return apps


def build(app, version, work, out_dir):
    # a web app is a web page: it needs the real network, like the browser it runs in
    fields = dict(app, version=version, net="real")
    pkg_work = os.path.join(work, app["name"])
    os.makedirs(pkg_work)
    texts = {"web.app": "url=%s\n" % app["url"], "store.meta": store.meta_text(fields),
             "start": opkstart.system_start("webapp")}
    files = []
    for name, text in texts.items():
        store.write(os.path.join(pkg_work, name), text)
        files.append((name, os.path.join(pkg_work, name)))
    symbol = os.path.join(pkg_work, "symbol")
    store.build_symbol(store.icon_bundle(app["icon"]), symbol)
    files.append(("symbol", symbol))
    recipe = store.write_recipe(pkg_work, fields, files, NEEDS)
    package = os.path.join(out_dir, "%s-%s.opk" % (app["name"], version.split(".")[0]))
    subprocess.run([sys.executable, "-I", opkpfad.path_2(), "bauen", recipe, "-o", package], check=True)
    shutil.copy(os.path.join(pkg_work, "store.meta"), os.path.join(out_dir, app["name"] + ".store.meta"))
    return package


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--out", required=True)
    parser.add_argument("--key", help="sign the feed with this key")
    parser.add_argument("--version", default="1.0.0")
    args = parser.parse_args()
    os.makedirs(args.out, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="webapps.") as work:
        for app in read_apps():
            print("webapps: %s" % os.path.basename(build(app, args.version, work, args.out)))
    if args.key:
        store.sign(args.out, args.key)


if __name__ == "__main__":
    main()
