import json
import statistics
import sys

ROWS = [
    ("boot_seconds", "Boot to login/desktop (s)"),
    ("vcpu_cpu_pct_sum", "Idle guest CPU, host view, all vCPUs (%)"),
    ("host_busy_pct", "Host busy during idle sample (%)"),
    ("host_load1", "Host load1 at sample"),
    ("qemu_rss_mib", "Idle RAM, QEMU RSS (MiB)"),
    ("used_mib", "Idle RAM used (MiB)"),
]
COLUMNS = ("osum", "ubuntu", "native")
SLOWER_LIMIT = 1.5


def median_of(runs, guest, key):
    values = [run[key] for run in runs if run["guest"] == guest and run.get(key) is not None]
    return statistics.median(values) if values else None


def format_cell(value):
    return "-" if value is None else f"{value:g}"


def ratio(osum, ubuntu):
    if osum is None or not ubuntu:
        return None
    return round(osum / ubuntu, 2)


def build(runs):
    lines = ["| Metric | osum | Ubuntu guest | Ubuntu native | osum / Ubuntu guest |", "|---|---|---|---|---|"]
    for key, label in ROWS:
        cells = [median_of(runs, guest, key) for guest in COLUMNS]
        if all(cell is None for cell in cells):
            continue
        quotient = ratio(cells[0], cells[1])
        flag = " **>1.5x**" if quotient is not None and quotient > SLOWER_LIMIT else ""
        lines.append(f"| {label} | " + " | ".join(format_cell(cell) for cell in cells) + f" | {format_cell(quotient)}{flag} |")
    return "\n".join(lines)


if __name__ == "__main__":
    with open(sys.argv[1]) as results:
        print(build([json.loads(line) for line in results if line.strip()]))
