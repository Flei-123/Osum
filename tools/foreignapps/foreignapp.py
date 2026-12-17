#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""foreignapp inspect|convert <file>: plan or build a local app package from a .deb or AppImage."""
import argparse
import json
import os
import shutil
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import fa_appimage
import fa_deb
import fa_plan
import fa_safe


def read_lines(path):
    return [l.strip() for l in open(path, encoding="utf-8")] if path else []


def main(argv=None):
    parser = argparse.ArgumentParser()
    parser.add_argument("action", choices=("inspect", "convert"))
    parser.add_argument("file")
    parser.add_argument("--out", help="output dir for convert")
    parser.add_argument("--launcher", help="start program embedded as 'start' (convert)")
    parser.add_argument("--installed-files", help="list of /-less paths owned by installed apps")
    parser.add_argument("--installed-names", help="list of installed app names")
    args = parser.parse_args(argv)
    work = tempfile.mkdtemp(prefix="foreignapp.")
    try:
        stage = os.path.join(work, "stage")
        os.makedirs(stage)
        plan = fa_plan.inspect(args.file, stage, installed_files=read_lines(args.installed_files),
                               installed_names=read_lines(args.installed_names))
        printable = {k: v for k, v in plan.items() if k != "files"}
        printable["file_count"] = len(plan["files"])
        print(json.dumps(printable, indent=2, sort_keys=True))
        if args.action == "convert" and plan["ok"]:
            if not (args.out and args.launcher):
                parser.error("convert needs --out and --launcher")
            import fa_build
            print("package: " + fa_build.build(plan, stage, args.out, args.launcher, work))
        return 0 if plan["ok"] else 1
    except (fa_appimage.AppImageError, fa_deb.DebError, fa_safe.UnsafeArchive, ValueError) as err:
        print("foreignapp: %s" % err, file=sys.stderr)
        return 2
    finally:
        shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
