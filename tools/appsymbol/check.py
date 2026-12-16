#!/usr/bin/env python3
"""Every GUI program's window app id must name a bundle that ships a symbol.

The taskbar, title bar, Alt+Tab and task manager look the window symbol up
by the app id a program passes to `fuiscene.set_app`. An id without a bundle
(`assets/apps/<id>.osp` or `pakete/<id>/`) ends in the letter-tile fallback
(wmd_chcap.ch_icon_letter). Known offenders live in known.txt, which may only
shrink.
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
KNOWN = pathlib.Path(__file__).with_name("known.txt")
CALL = re.compile(r"fuiscene\.set_app\(\(?&(\w+)\[")
SYMBOL_FILES = ("symbol.svg", "symbol.osym", "symbol.txt")


def literal(src, name):
    m = re.search(r"static mut %s: \[u8; \d+\] = \"([^\"\\]*)\\0\"" % re.escape(name), src)
    return m.group(1) if m else None


def registry_dirs(app):
    """Symbol folders the image build registers under /usr/share/appreg/<app> (appreg.symbol_for reads them first)."""
    for table in ("tools/svg/apps.tsv", "tools/appreg/alias.tsv"):
        for line in (ROOT / table).read_text().splitlines():
            cols = line.split("\t")
            if cols[0] == app and not line.startswith("#"):
                yield ROOT / cols[-1]


def bundle_has_symbol(app):
    dirs = (ROOT / "assets/apps" / (app + ".osp"), ROOT / "pakete" / app, *registry_dirs(app))
    return any((d / f).is_file() for d in dirs for f in SYMBOL_FILES)


def offenders():
    found = set()
    for path in sorted((ROOT / "kernel/user").rglob("*.fi")):
        src = path.read_bytes().decode("utf-8", "replace")
        for var in CALL.findall(src):
            app = literal(src, var)
            if app and not bundle_has_symbol(app):
                found.add("%s %s" % (path.relative_to(ROOT), app))
    return found


def main():
    known = {l.strip() for l in KNOWN.read_text().splitlines() if l.strip() and not l.startswith("#")}
    now = offenders()
    new = sorted(now - known)
    gone = sorted(known - now)
    for line in new:
        print("FAIL no bundle symbol for app id: " + line)
    for line in gone:
        print("NOTE fixed, drop from known.txt: " + line)
    print("appsymbol: %d offenders, %d known, %d new" % (len(now), len(known), len(new)))
    return 1 if new or gone else 0


if __name__ == "__main__":
    sys.exit(main())
