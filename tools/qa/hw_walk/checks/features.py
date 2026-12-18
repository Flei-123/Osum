"""Hardware feature ladder (docs/HWFEATURES.md): /proc/features, the same read on every device."""
from kv import as_int, tokens
from registry import group
from report import fail, info, verdict, warn

G = "features"
COMMAND = "/bin/cat /proc/features"
KNOWN_STATUS = ("off", "manual", "forced_off", "banned", "armed", "confirmed", "default", "pending")


def parse(text):
    """-> (header {key: value}, [feature dict])."""
    header, rows = {}, []
    for line in text.splitlines():
        parts = line.split()
        if len(parts) >= 2 and parts[0] == "feature":
            row = tokens(line)
            row["name"] = parts[1]
            rows.append(row)
        elif len(parts) >= 2:
            header[parts[0]] = " ".join(parts[1:])
    return header, rows


@group(G, commands=[COMMAND])
def features(ctx):
    header, rows = parse(ctx.text(COMMAND))
    if not rows:
        return [fail(G, "/proc/features", "no ladder in this build (update the device)")]
    out = [verdict(G, "state store", header.get("store") in ("valid", "fresh"), "store=%s journal=%s%s" % (
        header.get("store"), header.get("journal"), " (lost: the CMOS bytes do not survive a reboot here, the ladder cannot arm anything)" if header.get("store") == "lost" else ""))]
    armed = [r["name"] for r in rows if r.get("status") == "armed"]
    out.append(verdict(G, "at most one feature armed", len(armed) <= 1, "armed: %s" % (", ".join(armed) or "none")))
    out.append(verdict(G, "known status words", all(r.get("status") in KNOWN_STATUS for r in rows), " ".join("%s=%s" % (r["name"], r.get("status")) for r in rows)))
    held = header.get("arming") == "held_no_watchdog"
    out.append(verdict(G, "ladder can arm (watchdog running)", not held, "arming=%s" % header.get("arming"), otherwise="WARN"))
    for r in rows:
        if r.get("status") == "banned":
            out.append(warn(G, "banned: " + r["name"], "reason=%s strikes=%s (clean ban, retry: echo %s > /tmp/feat.retry)" % (r.get("reason"), r.get("strikes"), r["name"])))
        elif as_int(r.get("strikes")) > 0:
            out.append(warn(G, "strike: " + r["name"], "strikes=%s reason=%s status=%s" % (r.get("strikes"), r.get("reason"), r.get("status"))))
    out.append(info(G, "summary", "confirmed=%d pending=%d banned=%d" % tuple(sum(1 for r in rows if r.get("status") == s) for s in ("confirmed", "pending", "banned"))))
    return out
