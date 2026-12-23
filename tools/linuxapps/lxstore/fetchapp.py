#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""fetchapp.py <name>: download one deb app of ../deb-apps.tsv (hash checked) and print the cached path."""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import debset
import fetch
import mkdebpkgs
import mkpkgs


def main():
    apps = {a["name"]: a for a in mkpkgs.read_registry(mkdebpkgs.REGISTRY, mkpkgs.DEB_COLUMNS)}
    app = apps.get(sys.argv[1] if len(sys.argv) > 1 else "")
    if not app or not app["source"].startswith("deb:"):
        sys.exit("usage: fetchapp.py <app with a deb source in deb-apps.tsv>")
    _kind, sha, url = app["source"].split(":", 2)
    print(fetch.fetch_verified(url, sha, debset.DEFAULT_CACHE))


if __name__ == "__main__":
    main()
