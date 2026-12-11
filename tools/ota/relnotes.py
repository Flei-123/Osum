#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Renders the signed release-notes file (CHANGES-<build>.txt) of a system build.

Source of the plain-language part: docs/release-notes.tsv, one change per line `<group>|<de>|<en>` with group
n (new), i (improved), f (fixed). A change belongs to the build of the commit that ADDED its line (git blame,
build = commits up to it), so nobody numbers entries by hand and a device that skipped builds still gets every
change newer than its own build (the settings page filters on its running build).
Developer part: the last commit subjects, kept behind the "Details" toggle of the page.

Output lines (what kernel/user/settings/setrelnotes.fi reads):
    <build>|<n|i|f>|<de>|<en>        <build>|d|<commit subject>

  python3 -I tools/ota/relnotes.py --build N [--source FILE] [--notes TEXT] [--details K]
  python3 -I tools/ota/relnotes.py --selftest
"""
import os
import subprocess
import sys

NOTES_MAX = 3900          # kernel/user/ota/otacmd.fi SU_NOTES_MAX: the signed file must fit the device buffer
DETAIL_COMMITS = 12
SUBJECT_MAX = 90
GROUPS = "nif"
SOURCE = "docs/release-notes.tsv"


def git(*args):
    return subprocess.run(["git"] + list(args), check=True, capture_output=True, text=True).stdout


def clean(text):
    # "|" separates fields and a line break would end the record
    return " ".join(text.replace("|", "/").split())


def parse_source(path):
    rows = []
    for number, line in enumerate(open(path, encoding="utf-8").read().splitlines(), 1):
        if not line.strip() or line.startswith("#"):
            continue
        parts = line.split("|")
        if len(parts) != 3 or parts[0] not in GROUPS or not parts[1].strip() or not parts[2].strip():
            raise SystemExit("%s:%d: want <n|i|f>|<de>|<en>" % (path, number))
        rows.append((number, parts[0], clean(parts[1]), clean(parts[2])))
    return rows


def blame_builds(path, current):
    """line number -> build of the commit that added the line (uncommitted lines count as the current build)."""
    builds, cache, sha_of_line = {}, {}, {}
    try:
        blame = git("blame", "--line-porcelain", "--", path)
    except subprocess.CalledProcessError:
        return builds                       # not tracked yet: every line is part of the current build
    for entry in blame.split("\n"):
        head = entry.split(" ")
        if len(head) >= 3 and len(head[0]) == 40 and head[1].isdigit() and head[2].isdigit():
            sha_of_line[int(head[2])] = head[0]
    for line_no, sha in sha_of_line.items():
        if set(sha) == {"0"}:
            builds[line_no] = current
            continue
        if sha not in cache:
            cache[sha] = int(git("rev-list", "--count", sha).strip())
        builds[line_no] = cache[sha]
    return builds


def detail_lines(current, extra, count):
    out = []
    if extra:
        out.append("%d|d|%s" % (current, clean(extra)[:SUBJECT_MAX]))
    for sha in git("log", "-n", str(count), "--no-merges", "--format=%H").split():
        build = int(git("rev-list", "--count", sha).strip())
        subject = clean(git("log", "-n", "1", "--format=%s", sha))[:SUBJECT_MAX]
        out.append("%d|d|%s" % (build, subject))
    return out


def render(current, source, extra, details):
    rows = parse_source(source) if os.path.exists(source) else []
    builds = blame_builds(source, current) if rows else {}
    user = ["%d|%s|%s|%s" % (builds.get(n, current), g, de, en) for n, g, de, en in rows]
    user.sort(key=lambda s: -int(s.split("|", 1)[0]))
    lines = user[:]
    for detail in detail_lines(current, extra, details):
        lines.append(detail)
    # Oldest details go first, then the oldest plain entries: the newest changes are what a device lacks.
    while len("\n".join(lines)) + 1 > NOTES_MAX and lines:
        drop = max((i for i, s in enumerate(lines) if "|d|" in s), default=len(lines) - 1)
        del lines[drop]
    return "\n".join(lines) + "\n"


def selftest():
    import tempfile
    with tempfile.TemporaryDirectory() as tmp:
        os.chdir(tmp)
        git("init", "-q")
        open("a", "w").write("1")
        git("add", "a"); git("commit", "-q", "-m", "first | commit")
        open("rn.tsv", "w").write("# note\nn|Neu eins|New one\n")
        git("add", "rn.tsv"); git("commit", "-q", "-m", "notes")
        open("rn.tsv", "a").write("f|Behoben zwei|Fixed two\n")
        out = render(2, "rn.tsv", "", 5).splitlines()
        assert "2|n|Neu eins|New one" in out, out
        assert "2|f|Behoben zwei|Fixed two" in out, out          # uncommitted -> current build
        assert "1|d|first / commit" in out, out                   # "|" cannot break the record
        assert all(len(l.split("|")) in (3, 4) for l in out), out
        git("add", "rn.tsv"); git("commit", "-q", "-m", "more")
        again = render(3, "rn.tsv", "", 5).splitlines()
        assert "2|n|Neu eins|New one" in again and "3|f|Behoben zwei|Fixed two" in again, again
        big = render(3, "rn.tsv", "x" * 5000, 5)
        assert len(big) <= NOTES_MAX
    print("relnotes selftest: ok")


def main(argv):
    if "--selftest" in argv:
        selftest()
        return
    opt = {"--build": None, "--source": SOURCE, "--notes": "", "--details": str(DETAIL_COMMITS)}
    for flag in opt:
        if flag in argv:
            opt[flag] = argv[argv.index(flag) + 1]
    if opt["--build"] is None or not opt["--build"].isdigit():
        raise SystemExit(__doc__)
    sys.stdout.write(render(int(opt["--build"]), opt["--source"], opt["--notes"], int(opt["--details"])))


if __name__ == "__main__":
    main(sys.argv[1:])
