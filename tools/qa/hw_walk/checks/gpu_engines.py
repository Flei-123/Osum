"""Vendor-neutral GPU health from /proc/gpu: engine counters at idle and the compositor's hardware path.

Fields: docs/PROC-GPU.md. The engine counters are cumulative, so the share is a delta over a window of two reads.
"""
import time

from kv import as_int
from registry import group
from report import fail, info, verdict

G = "gpu_engines"
COMMAND = "/bin/grep gpu0. /proc/gpu"
ENGINES = ("eng_render", "eng_copy", "eng_video", "eng_enhance")
IDLE_WINDOW_SECONDS = 20
# A counter bug (power-gated engine read as busy, 18.12.2026) shows as 1000 per mille; a real idle desktop stays far below.
IDLE_MAX_PER_MILLE = 500


def parse(text):
    """`gpu0.<key> <value>` lines -> {key: int}."""
    out = {}
    for line in text.splitlines():
        parts = line.split()
        if len(parts) == 2 and parts[0].startswith("gpu0."):
            out[parts[0][len("gpu0."):]] = as_int(parts[1], -1)
    return out


@group(G, commands=[COMMAND])
def gpu_engines(ctx):
    before = parse(ctx.text(COMMAND))
    if "eng_n" not in before:
        return [info(G, "engine counters", "no gpu0.eng_n in /proc/gpu: this kernel or GPU has no engine sampling")]
    time.sleep(IDLE_WINDOW_SECONDS)
    after = parse(ctx.fresh_text(COMMAND))
    if "eng_n" not in after:
        return [fail(G, "engine counters", "/proc/gpu stopped answering during the idle window")]
    samples = after["eng_n"] - before["eng_n"]
    out = [verdict(G, "engine sampling runs", samples > 0, "eng_n +%d in %d s" % (samples, IDLE_WINDOW_SECONDS))]
    if samples > 0:
        shares = {e: (after.get(e, 0) - before.get(e, 0)) * 1000 // samples for e in ENGINES}
        busy = {e: pm for e, pm in shares.items() if pm > IDLE_MAX_PER_MILLE}
        out.append(verdict(G, "engines idle at idle", not busy, " ".join("%s=%d" % (e[4:], pm) for e, pm in shares.items()) + " per mille"))
    fallback = after.get("comp_eng_fallback")
    if fallback is not None:
        out.append(verdict(G, "compositor without fallback", fallback == 0,
                           "comp_eng_ops=%s fallback=%s declined=%s" % (after.get("comp_eng_ops"), fallback, after.get("comp_eng_declined"))))
    return out
