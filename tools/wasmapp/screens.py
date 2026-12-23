#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Runs one WASM app in the Node host (the pixels /bin/wasmhost gives) over theme x scale x language, writes a PNG
per combination plus sheet.png, and checks what the pictures can prove. The app says how in <app>/screens."""
import argparse
import itertools
import os
import subprocess
import sys

from PIL import Image

THEMES = ("light", "dark")
SCALES = (100, 150, 200)
LANGS = ("de", "en")
RUN_TIMEOUT_SECONDS = 60
SHEET_GAP = 12
SHEET_BACKGROUND = (128, 128, 128)


class Checks:
    def __init__(self):
        self.failed = 0

    def that(self, condition, text):
        print("  %s  %s" % ("OK  " if condition else "FAIL", text))
        self.failed += 0 if condition else 1
        return condition


def read_screens(path):
    """`size=WxH` (the app's window in design points) and `input=` (the host's input script, design points)."""
    fields = dict(line.rstrip("\n").split("=", 1) for line in open(path, encoding="utf-8")
                  if "=" in line and not line.startswith("#"))
    return fields["size"], fields["input"]


class Host:
    def __init__(self, args, size):
        self.base = ["node", os.path.join(args.firn, "tools", "wasm", "apphost.mjs"), args.wasm,
                     "--font=" + args.font, "--size=" + size]
        self.out = args.out

    def render(self, name, theme="light", scale=100, lang="en", data=None, script=None):
        """The frame as an image, or None when the app failed (the host's message is printed)."""
        ppm = os.path.join(self.out, name + ".ppm")
        cmd = self.base + ["--theme=" + theme, "--scale=%d" % scale, "--lang=" + lang, "--ppm=" + ppm]
        cmd += ["--data-dir=" + data] if data else []
        cmd += ["--input=" + script] if script else []
        p = subprocess.run(cmd, capture_output=True, text=True, timeout=RUN_TIMEOUT_SECONDS)
        if p.returncode or not os.path.isfile(ppm):
            print("\n".join((p.stdout + p.stderr).splitlines()[:8]))
            return None
        image = Image.open(ppm).convert("RGB")
        image.save(os.path.join(self.out, name + ".png"))
        os.remove(ppm)
        return image


def check_matrix(host, size, script, checks):
    """Renders every combination with the app filled by the input script."""
    width, height = (int(v) for v in size.split("x"))
    shots = {}
    for theme, scale, lang in itertools.product(THEMES, SCALES, LANGS):
        shots[theme, scale, lang] = host.render("%s-%s-%d" % (lang, theme, scale), theme, scale, lang, script=script)
    if not checks.that(all(shots.values()), "%d combinations of theme, scale and language render" % len(shots)):
        return None
    checks.that(all(shots[t, s, l].size == (width * s // 100, height * s // 100) for t, s, l in shots),
                "the picture grows with the scale (100/150/200 %)")
    checks.that(all(shots["light", s, l].tobytes() != shots["dark", s, l].tobytes()
                    for s, l in itertools.product(SCALES, LANGS)), "dark differs from light")
    checks.that(all(shots[t, s, "de"].tobytes() != shots[t, s, "en"].tobytes()
                    for t, s in itertools.product(THEMES, SCALES)), "German differs from English")
    return shots


def check_persistence(host, script, data, checks):
    empty = host.render("fresh")
    filled = host.render("filled", data=data, script=script)
    restarted = host.render("restarted", data=data)
    if not checks.that(all((empty, filled, restarted)), "the app renders fresh, filled and after a restart"):
        return
    checks.that(filled.tobytes() != empty.tobytes(), "the input script changes the picture")
    saved = os.path.isdir(os.path.join(data, "kv")) and bool(os.listdir(os.path.join(data, "kv")))
    checks.that(saved, "something is saved in the app's data folder")
    checks.that(restarted.tobytes() != empty.tobytes(), "after a restart the saved data shows again")


def write_sheet(shots, path):
    """All combinations side by side at 100 % size: one picture to look at."""
    width, height = shots["light", 100, "de"].size
    rows = list(itertools.product(LANGS, THEMES))
    sheet = Image.new("RGB", (len(SCALES) * (width + SHEET_GAP), len(rows) * (height + SHEET_GAP)), SHEET_BACKGROUND)
    for y, (lang, theme) in enumerate(rows):
        for x, scale in enumerate(SCALES):
            thumb = shots[theme, scale, lang].resize((width, height), Image.LANCZOS)
            sheet.paste(thumb, (x * (width + SHEET_GAP), y * (height + SHEET_GAP)))
    sheet.save(path)


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    for name in ("wasm", "screens", "firn", "font", "out"):
        ap.add_argument("--" + name, required=True)
    args = ap.parse_args()
    os.makedirs(args.out, exist_ok=True)
    size, script = read_screens(args.screens)
    host, checks = Host(args, size), Checks()
    shots = check_matrix(host, size, script, checks)
    if shots:
        write_sheet(shots, os.path.join(args.out, "sheet.png"))
    check_persistence(host, script, os.path.join(args.out, "data"), checks)
    return 1 if checks.failed else 0


if __name__ == "__main__":
    sys.exit(main())
