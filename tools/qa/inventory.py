#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Gate inventory: one row per gate from data that already exists (no gate is re-run).

Sources: tools/qa/gates.tsv + runners.tsv (manifest), ~/.cache/osum-gates/times.tsv (every `gates.sh --run`),
lastgreen.tsv (nightly baseline), nightly reports (NEW red lines), expected-red.txt (known-red baseline).

  inventory.py [--times FILE] [--reports DIR] [--out-dir docs]   write gate-inventory.tsv + GATE-INVENTORY.md
"""
import argparse
import collections
import datetime
import os
import re
import statistics
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
QA = os.path.join(ROOT, "tools", "qa")
CACHE = os.path.join(os.environ.get("XDG_CACHE_HOME") or os.path.expanduser("~/.cache"), "osum-gates")
REPORTS = os.environ.get("QA_REPORT_DIR", "/root/jarvis/data/projects_kb/orientos/reports")
REAL_RCS = ("rc=0", "rc=1")  # 143/124/75/127 are kills, time limits and missing tools: no verdict
MIN_RUNS_ALWAYS_RED = 5
IDLE_DAYS = 30
SCRIPT_RE = re.compile(r"tools/[A-Za-z0-9_./-]+\.sh")
NEW_RED_RE = re.compile(r"^- ([\w.-]+): NEW red")
COLUMNS = ("gate", "tier", "needs", "runs", "median_s", "p90_s", "pass_pct", "flaky_days", "multi_run_days",
           "last_run", "last_find", "known_red_cases", "uses_qemu", "flags")


def read_tsv(path):
    if not os.path.exists(path):
        return []
    with open(path, encoding="utf-8") as fh:
        lines = fh.read().splitlines()
    return [ln.split("\t") for ln in lines[1:] if ln.strip()]


def load_manifest():
    gates = collections.OrderedDict()
    for r in read_tsv(os.path.join(QA, "gates.tsv")):
        gates[r[0]] = {"tier": r[1], "needs": r[2], "paths": r[3], "source": r[4]}
    runners = {r[0]: r[1] for r in read_tsv(os.path.join(QA, "runners.tsv"))}
    return gates, runners


def load_times(path):
    runs = collections.defaultdict(list)
    for r in read_tsv_noheader(path):
        if len(r) == 4:
            runs[r[0]].append((r[2], int(r[1]), r[3]))
    return runs


def read_tsv_noheader(path):
    if not os.path.exists(path):
        return []
    with open(path, encoding="utf-8") as fh:
        return [ln.split("\t") for ln in fh.read().splitlines() if ln.strip()]


def load_nightly_finds(reports_dir):
    finds = {}
    if not os.path.isdir(reports_dir):
        return finds
    for name in sorted(os.listdir(reports_dir)):
        if not name.endswith("_nightly-gates.md"):
            continue
        day = datetime.datetime.strptime(name[:8], "%Y%m%d").strftime("%Y-%m-%d")
        with open(os.path.join(reports_dir, name), encoding="utf-8") as fh:
            for line in fh:
                m = NEW_RED_RE.match(line)
                if m:
                    finds[m.group(1)] = day
    return finds


def load_known_red():
    cases = collections.Counter()
    path = os.path.join(QA, "expected-red.txt")
    for line in open(path, encoding="utf-8").read().splitlines():
        if line.strip() and not line.startswith("#"):
            cases[line.split(" | ")[0].strip()] += 1
    return cases


def runner_script(gate, runners):
    """Script path under tools/ without .sh -- the same key redcheck.sh and expected-red.txt use."""
    command = runners.get(gate)
    if command is None:
        return "%s/run" % gate, "tools/%s/run.sh" % gate
    m = SCRIPT_RE.search(command)
    if not m:
        return None, None
    path = m.group(0)
    return path[len("tools/"):-len(".sh")], path


def script_uses_qemu(script_path):
    if not script_path:
        return False
    folder = os.path.dirname(os.path.join(ROOT, script_path))
    if not os.path.isdir(folder):
        return False
    for name in os.listdir(folder):
        full = os.path.join(folder, name)
        if name.endswith((".sh", ".py")) and os.path.isfile(full):
            if "qemu" in open(full, encoding="utf-8", errors="replace").read():
                return True
    return False


def percentile(values, pct):
    ordered = sorted(values)
    return ordered[min(len(ordered) - 1, int(len(ordered) * pct / 100))]


def flake_days(real):
    """Days on which the same gate both passed and failed. Proxy only: the runs may be different commits."""
    by_day = collections.defaultdict(set)
    count = collections.Counter()
    for day, _secs, rc in real:
        by_day[day].add(rc)
        count[day] += 1
    multi = [d for d in by_day if count[d] >= 2]
    return sum(1 for d in multi if len(by_day[d]) == 2), len(multi)


def last_find(real):
    """Date of the last pass->fail transition in the run history."""
    found = ""
    for prev, cur in zip(real, real[1:]):
        if prev[2] == "rc=0" and cur[2] == "rc=1":
            found = cur[0]
    return found


def row_for(gate, meta, runners, runs, nightly_finds, known_red):
    key, script = runner_script(gate, runners)
    history = runs.get(gate, [])
    real = [r for r in history if r[2] in REAL_RCS]
    secs = [r[1] for r in real]
    flaky, multi = flake_days(real)
    find = max(last_find(real), nightly_finds.get(gate, ""))
    row = {
        "gate": gate, "tier": meta["tier"], "needs": meta["needs"], "runs": len(history),
        "median_s": int(statistics.median(secs)) if secs else "",
        "p90_s": percentile(secs, 90) if secs else "",
        "pass_pct": int(100 * sum(1 for r in real if r[2] == "rc=0") / len(real)) if real else "",
        "flaky_days": flaky, "multi_run_days": multi,
        "last_run": max((r[0] for r in history), default=""),
        "last_find": find, "known_red_cases": known_red.get(key, 0),
        "uses_qemu": "yes" if script_uses_qemu(script) else "no",
    }
    row["flags"] = ",".join(flags_for(row, real, script, runners.get(gate)))
    return row


def flags_for(row, real, script, command):
    flags = []
    if command != "-" and script and not os.path.exists(os.path.join(ROOT, script)):
        flags.append("dead:no-script")
    if command == "-":
        flags.append("doc-row")
    if row["runs"] == 0 and command != "-":
        flags.append("never-run")
    if len(real) >= MIN_RUNS_ALWAYS_RED and row["pass_pct"] == 0:
        flags.append("dead?:always-red")
    if row["last_run"] and row["last_run"] < idle_cutoff():
        flags.append("idle-%dd" % IDLE_DAYS)
    if row["multi_run_days"] and row["flaky_days"] * 4 >= row["multi_run_days"] and row["flaky_days"] >= 2:
        flags.append("flaky?")
    return flags


def idle_cutoff():
    return (datetime.date.today() - datetime.timedelta(days=IDLE_DAYS)).isoformat()


def mark_duplicates(rows, runners):
    """Two gates that run the same script command are one test twice (never auto-removed)."""
    by_command = collections.defaultdict(list)
    for row in rows:
        command = runners.get(row["gate"])
        if command and command != "-":
            by_command[command].append(row)
    for group in by_command.values():
        if len(group) < 2:
            continue
        for row in group:
            others = ",".join(o["gate"] for o in group if o is not row)
            row["flags"] = (row["flags"] + "," if row["flags"] else "") + "dup-of:" + others


def summarize(rows):
    tiers = collections.OrderedDict()
    for tier in ("quick", "full", "nightly"):
        sel = [r for r in rows if r["tier"] == tier]
        timed = [r["median_s"] for r in sel if r["median_s"] != ""]
        tiers[tier] = (len(sel), len(timed), sum(timed))
    return tiers


def write_outputs(rows, out_dir):
    tsv = os.path.join(out_dir, "gate-inventory.tsv")
    with open(tsv, "w", encoding="utf-8") as fh:
        fh.write("\t".join(COLUMNS) + "\n")
        for row in rows:
            fh.write("\t".join(str(row[c]) for c in COLUMNS) + "\n")
    with open(os.path.join(out_dir, "GATE-INVENTORY.md"), "w", encoding="utf-8") as fh:
        fh.write(render_markdown(rows))
    return tsv


def table(rows, cols):
    lines = ["| " + " | ".join(cols) + " |", "|" + "---|" * len(cols)]
    for r in rows:
        lines.append("| " + " | ".join(str(r[c]) for c in cols) + " |")
    return "\n".join(lines)


def render_markdown(rows):
    tiers = summarize(rows)
    flagged = collections.Counter(f.split(":")[0] for r in rows for f in r["flags"].split(",") if f)
    slow = sorted((r for r in rows if r["median_s"] != ""), key=lambda r: -r["median_s"])[:15]
    flaky = sorted((r for r in rows if "flaky?" in r["flags"]), key=lambda r: -r["flaky_days"])[:15]
    dead = [r for r in rows if "dead:" in r["flags"]]
    always_red = sorted((r for r in rows if "dead?" in r["flags"]), key=lambda r: r["tier"])
    dups = [r for r in rows if "dup-of" in r["flags"]]
    out = ["# Gate inventory", "",
           "Generated by `python3 tools/qa/inventory.py` (Phase 0 CI pyramid, r1887). Do not edit by hand. Full table: "
           "`docs/gate-inventory.tsv` (%d gates)." % len(rows), "",
           "## Key figure", "",
           "- Gates in the manifest: **%d**" % len(rows),
           "- Tiers: " + ", ".join("%s %d (timed %d, sum of medians %d min)" % (t, n, k, s // 60)
                                   for t, (n, k, s) in tiers.items()),
           "- Flags: " + ", ".join("%s %d" % kv for kv in sorted(flagged.items())), "",
           "## How the numbers are made", "",
           "- No gate was re-run. Source: every `gates.sh --run` appends `gate, seconds, date, rc` to "
           "`~/.cache/osum-gates/times.tsv`; nightly reports and `expected-red.txt` add the red history.",
           "- `median_s` / `p90_s` are wall seconds INCLUDING the wait in the `heavy` queue, so they overstate the pure run time "
           "(smoke-ps2 shows ~1100 s). Use them for ranking, not as exact costs.",
           "- `pass_pct`: share of rc=0 among rc 0/1 runs (kills 143/124/75 and missing-tool 127 are not counted).",
           "- `flaky_days` / `multi_run_days`: days with >=2 runs where the same gate both passed and failed. This is a "
           "PROXY: the runs may be different commits, so a real regression looks like a flake. Treat `flaky?` as "
           "\"look at it\", not as proof.",
           "- `last_find`: date of the last pass->fail transition in the run history or the last `NEW red` in a nightly report.",
           "- `uses_qemu`: the runner folder mentions qemu (heuristic). `needs` is the manifest value and is wrong for some "
           "gates (e.g. `-` with a QEMU runner).", "",
           "## Flags", "",
           "- `dead:no-script` runner script missing; `doc-row` no runner; `never-run` no entry in times.tsv; "
           "`dead?:always-red` >=%d real runs, never green; `idle-%dd` last run older than %d days (path-selected gates "
           "only run when their files change, so this is informational); `dup-of:` same runner command as another gate; "
           "`flaky?` see above." % (MIN_RUNS_ALWAYS_RED, IDLE_DAYS, IDLE_DAYS),
           "- Nothing is deleted on these flags alone. They are candidates for a human check.", "",
           "## Slowest 15 (median wall seconds)", "", table(slow, ("gate", "tier", "runs", "median_s", "pass_pct", "flags")), "",
           "## Flake candidates (top 15)", "", table(flaky, ("gate", "tier", "runs", "pass_pct", "flaky_days", "multi_run_days")), "",
           "## Dead gates (script missing)", "",
           table(dead, ("gate", "tier", "runs", "flags")) if dead else "none", "",
           "## Always red (never green in >=%d real runs)" % MIN_RUNS_ALWAYS_RED, "",
           "Candidates only: a median of a few seconds usually means the gate dies at its start (missing build, tool or image), "
           "not that its idea is dead.", "",
           table(always_red, ("gate", "tier", "runs", "median_s", "last_run", "known_red_cases")), "",
           "## Duplicate runner commands", "",
           table(dups, ("gate", "tier", "flags")) if dups else "none", ""]
    return "\n".join(out)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--times", default=os.path.join(CACHE, "times.tsv"))
    ap.add_argument("--reports", default=REPORTS)
    ap.add_argument("--out-dir", default=os.path.join(ROOT, "docs"))
    args = ap.parse_args()
    gates, runners = load_manifest()
    runs = load_times(args.times)
    finds = load_nightly_finds(args.reports)
    known = load_known_red()
    rows = [row_for(g, m, runners, runs, finds, known) for g, m in gates.items()]
    mark_duplicates(rows, runners)
    print("wrote", write_outputs(rows, args.out_dir), "(%d gates)" % len(rows))
    return 0


if __name__ == "__main__":
    sys.exit(main())
