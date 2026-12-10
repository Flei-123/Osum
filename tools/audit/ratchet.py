import argparse
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import metrics  # noqa: E402

BASELINE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "baseline.json")
# Growth indicators, not chaos indicators: reported, never ratcheted.
INFO_ONLY = {"kernel_image_files", "kernel_image_lines"}


def compare(values, baseline):
    problems = []
    for key, limit in sorted(baseline.items()):
        value = values.get(key)
        if value is None:
            problems.append(f"FAIL {key}: metric disappeared")
        elif value > limit:
            problems.append(f"FAIL {key}: {value} > baseline {limit} (may only shrink)")
        elif value < limit:
            problems.append(f"STALE {key}: {value} < baseline {limit}, run ratchet.py --update")
        else:
            print(f"OK   {key} = {value}")
    return problems


def ratcheted(values):
    return {k: v for k, v in values.items() if k not in INFO_ONLY}


def main():
    parser = argparse.ArgumentParser(description="audit ratchet: chaos metrics may only shrink")
    parser.add_argument("--root", default=".")
    parser.add_argument("--update", action="store_true", help="lower the baseline to the current values")
    args = parser.parse_args()
    values = metrics.collect(args.root)
    with open(BASELINE, encoding="utf-8") as handle:
        baseline = json.load(handle)
    if args.update:
        grown = [k for k, v in ratcheted(values).items() if v > baseline.get(k, v)]
        if grown:
            sys.exit(f"ratchet: refusing to raise {', '.join(grown)}")
        with open(BASELINE, "w", encoding="utf-8") as handle:
            json.dump(ratcheted(values), handle, indent=1, sort_keys=True)
            handle.write("\n")
        return
    problems = compare(values, baseline)
    for line in problems:
        print(line)
    sys.exit(1 if problems else 0)


if __name__ == "__main__":
    main()
