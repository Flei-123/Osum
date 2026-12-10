import re
import statistics
import sys

SCROLL = re.compile(r"^FXSCROLL (-?\d+) t=(\d+)")
WHEEL = re.compile(r"^FXWHEEL ")
PAGE_DOWN = re.compile(r"^FXKEY PageDown")
SAME_ANIMATION_MAX_MS = 250
PERCENTILE_NINETY = 0.9


def phases(path):
    wheel_times, page_times, wheels = [], [], 0
    in_wheel, in_page = False, False
    with open(path, "rb") as handle:
        for raw in handle:
            text = raw.decode("utf-8", "replace")
            if WHEEL.match(text):
                in_wheel = not in_page
                wheels += 1
            if PAGE_DOWN.match(text):
                in_wheel, in_page = False, True
            match = SCROLL.match(text)
            if not match:
                continue
            if in_wheel:
                wheel_times.append(int(match.group(2)))
            elif in_page:
                page_times.append(int(match.group(2)))
    return wheel_times, page_times, wheels


def intervals(times):
    gaps = [later - earlier for earlier, later in zip(times, times[1:])]
    return [gap for gap in gaps if 0 < gap <= SAME_ANIMATION_MAX_MS]


def report(label, times, wheels):
    gaps = intervals(times)
    if not gaps:
        return "FXSTAT %s events=%d intervals=0" % (label, len(times))
    ordered = sorted(gaps)
    p90 = ordered[min(len(ordered) - 1, int(len(ordered) * PERCENTILE_NINETY))]
    return "FXSTAT %s events=%d wheels=%d intervals=%d median_ms=%.1f mean_ms=%.1f p90_ms=%d max_ms=%d" % (
        label, len(times), wheels, len(gaps), statistics.median(gaps), statistics.fmean(gaps), p90, max(gaps))


def main():
    wheel_times, page_times, wheels = phases(sys.argv[1])
    print(report("wheel", wheel_times, wheels))
    print(report("pgdn", page_times, 0))


main()
