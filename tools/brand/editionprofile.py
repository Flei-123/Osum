#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import brandvalues

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "themebook"))
import themefile

IDENTITY = ("PRODUCT", "KERNEL", "VENDOR", "SLUG", "WEB", "FEED")
DESIGN = ("THEME", "WALLPAPER", "APPS")
ID_PATTERN = re.compile(r"^[a-z0-9][a-z0-9-]{0,22}$")
AXES = ("SCHEME", "DARK_SCHEME", "MODE", "ACCENT", "SHAPE")
PLACEHOLDER = re.compile(r"\{\{([A-Z]+)\}\}")


def render(value, base):
    return PLACEHOLDER.sub(lambda m: base.get(m.group(1), m.group(0)), value)


def preset_axes(root, preset):
    path = os.path.join(root, "assets", "themes", preset + ".theme")
    if not os.path.isfile(path):
        sys.exit("editionprofile: unknown theme preset %s" % preset)
    look = themefile.look(path)
    return {key.lower(): look[key.lower()] for key in AXES if look.get(key.lower())}


def effective(root, name, base):
    values = brandvalues.read_conf(os.path.join(root, "editions", name + ".conf"))
    if name == "standard":
        values.update(base)
    for key in IDENTITY:
        values.setdefault(key, base[key])
    result = {key.lower(): render(values[key], base) for key in IDENTITY}
    for key in ("ID", "NAME") + DESIGN:
        if key in values:
            result[key.lower()] = render(values[key], base)
    if "theme" in result:
        result.update(preset_axes(root, result["theme"]))
    if not ID_PATTERN.match(result.get("id", "")):
        sys.exit("editionprofile: invalid id in editions/%s.conf" % name)
    if result["id"] != name:
        sys.exit("editionprofile: id %s does not match file name %s" % (result["id"], name))
    return result


def write_profile(out, values):
    folder = os.path.join(out, values["id"])
    os.makedirs(folder, exist_ok=True)
    with open(os.path.join(folder, "edition.conf"), "w", encoding="utf-8") as handle:
        for key, value in values.items():
            handle.write("%s=%s\n" % (key, value))


def main(argv):
    if len(argv) != 3:
        sys.exit("usage: editionprofile.py <repo root> <output dir>")
    root, out = argv[1:]
    base = brandvalues.load(os.path.join(root, "editions", "standard.conf"))
    names = sorted(n[:-5] for n in os.listdir(os.path.join(root, "editions")) if n.endswith(".conf"))
    names.sort(key=lambda n: n != "standard")
    for name in names:
        write_profile(out, effective(root, name, base))
    with open(os.path.join(out, "index"), "w", encoding="utf-8") as handle:
        handle.write("\n".join(names) + "\n")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
