#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Writes an INFO with every key the SDK knows, so the check can ask wasmhost's parser about each of them."""
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "sdk"))
import manifest  # noqa: E402

# Keys whose value wasmhost validates; every other key takes any text.
SAMPLES = {"id": "com.example.app", "web.entry": "app.wasm", "web.font": "app.ttf", "web.memory": "64",
           "perm": "storage", "sandbox": "files", "net": "none"}
STAMPED_BY_SDK = ["abi"]


def main():
    keys = sorted(set(manifest.KEYS_V1 + manifest.KEYS_V2 + STAMPED_BY_SDK + ["x-custom"]))
    for key in keys:
        print("%s=%s" % (key, SAMPLES.get(key, "1")))


if __name__ == "__main__":
    main()
