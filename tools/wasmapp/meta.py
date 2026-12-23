#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Static quality checks of one WASM app folder: manifest rights, icon, store texts, both languages."""
import os
import re
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "sdk"))
import wasmapp  # noqa: E402

STORE_KEYS = ("category", "name_de", "name_en", "short_de", "short_en", "long_de", "long_en")
CATALOGS = ("de", "en")


def keys_of(path):
    """The message keys of one .opmsg catalog."""
    if not os.path.isfile(path):
        return set()
    return set(re.findall(r"^([a-z0-9._-]+)\s*=", open(path, encoding="utf-8").read(), re.M))


def problems(app):
    found = []
    perms = [p for p in wasmapp.project_info(app).get("perm", "").split(",") if p]
    unknown = [p for p in perms if p not in wasmapp.WASMHOST_PERMS]
    if unknown:
        found.append("perm= names rights wasmhost does not know: " + ", ".join(unknown))
    if not os.path.isfile(os.path.join(app, "symbol.svg")):
        found.append("no symbol.svg (own icon)")
    store = os.path.join(app, "store.info")
    fields = wasmapp.project_info_file(store) if os.path.isfile(store) else {}
    missing = [k for k in STORE_KEYS if not fields.get(k)]
    if missing:
        found.append("store.info lacks: " + ", ".join(missing))
    de, en = (keys_of(os.path.join(app, "src", "locale", c + ".opmsg")) for c in CATALOGS)
    if not en or de != en:
        found.append("src/locale/de.opmsg and en.opmsg must exist with the same keys (differ: %s)"
                     % ", ".join(sorted(de ^ en)))
    return found


def main(argv):
    found = problems(argv[1])
    for text in found:
        print("  FAIL  " + text)
    if not found:
        print("  OK    manifest rights, icon, store texts DE+EN, both catalogs with the same keys")
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
