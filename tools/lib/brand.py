# SPDX-License-Identifier: GPL-2.0-only
import os
import re
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
sys.path.insert(0, os.path.join(ROOT, "tools", "brand"))
import brandvalues

PROFILE = os.path.join(ROOT, "editions", "standard.conf")


def load(profile=PROFILE):
    values = dict(brandvalues.load(profile))
    values["FILE"] = re.sub(r"[^a-z0-9-]", "", values["PRODUCT"].lower())
    if not values["FILE"]:
        sys.exit("brand.py: no file name derivable from product")
    return values


_values = load()
PRODUCT = _values["PRODUCT"]
KERNEL = _values["KERNEL"]
VENDOR = _values["VENDOR"]
SLUG = _values["SLUG"]
WEB = _values["WEB"]
FEED = _values["FEED"]
FILE = _values["FILE"]

if __name__ == "__main__":
    for name in sys.argv[1:] or ("PRODUCT",):
        print(_values[name])
