#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SHELL_LAYERS = ("L_MENU", "L_POPUP", "L_TIP")
COMPOSITOR_USERS = ("kernel/ui/wm/wmchrome.fi", "kernel/ui/wm/wmcompose.fi")
OPEN_CALL = re.compile(r"(?:open_plain|win_open_plain)\((?:[^()]|\([^()]*\))*?hostwinp\.(L_[A-Z]+)")


def read(rel):
    return open(os.path.join(ROOT, rel), encoding="utf-8", errors="replace").read()


def user_sources():
    base = os.path.join(ROOT, "kernel", "user")
    for dirpath, _, names in os.walk(base):
        for name in names:
            if name.endswith(".fi"):
                yield os.path.relpath(os.path.join(dirpath, name), ROOT)


def check_noblur(sources):
    return ["%s opts out of the shell glass (WS_NOBLUR)" % rel
            for rel, text in sources.items() if "hostwinp.WS_NOBLUR, 1" in text or "hostwinp.WS_NOBLUR, true" in text]


def check_compositor(texts):
    bad = []
    for rel, text in texts.items():
        if "wmblur.surface_alpha(" not in text:
            bad.append("%s does not take its alpha from wmblur.surface_alpha" % rel)
        if "FM_TB_ALPHA" in text:
            bad.append("%s mixes the shell alpha itself (FM_TB_ALPHA)" % rel)
    return bad


def check_blur_module(text):
    need = ("fn surface_alpha(", "fn shell_surface(", "FM_TB_ALPHA")
    return ["wmblur.fi lacks %s" % n for n in need if n not in text]


def run(sources, compositor, blur_text):
    return check_noblur(sources) + check_compositor(compositor) + check_blur_module(blur_text)


def selftest():
    good_compositor = {"a.fi": "x = wmblur.surface_alpha(state, i)"}
    good_blur = "fn surface_alpha(\nfn shell_surface(\nFM_TB_ALPHA"
    cases = [
        (run({"m.fi": "win_state(h, hostwinp.WS_NOBLUR, 1)"}, good_compositor, good_blur), True),
        (run({"m.fi": "nothing"}, {"a.fi": "alpha = form_or(state, FM_TB_ALPHA, 100)"}, good_blur), True),
        (run({"m.fi": "nothing"}, good_compositor, "fn blur_will("), True),
        (run({"m.fi": "nothing"}, good_compositor, good_blur), False),
    ]
    bad = [i for i, (errors, expect_errors) in enumerate(cases) if bool(errors) != expect_errors]
    for i in bad:
        print("SELFTEST fuisurface case %d wrong" % i)
    return 1 if bad else 0


def main():
    if len(sys.argv) > 1 and sys.argv[1] == "--selftest":
        return selftest()
    sources = {rel: read(rel) for rel in user_sources()}
    compositor = {rel: read(rel) for rel in COMPOSITOR_USERS}
    errors = run(sources, compositor, read("kernel/ui/wm/wmblur.fi"))
    shell = {}
    for rel, text in sources.items():
        for layer in OPEN_CALL.findall(text):
            shell[layer] = shell.get(layer, 0) + 1
    for e in errors:
        print("FAIL  " + e)
    print("fuisurface: windows by layer %s, %d violations" % (dict(sorted(shell.items())), len(errors)))
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
