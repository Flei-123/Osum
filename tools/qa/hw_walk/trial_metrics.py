# SPDX-License-Identifier: GPL-2.0-only
"""Trial results as project metrics. The script cannot call the agent tool project_metric itself, so it writes
metrics.json and prints the exact arguments to pass (project orientos)."""
import json
import os

from gpu_stages import comp_us_avg, hang_ms

PROJECT = "orientos"


def metric(key, value, unit, better, note=""):
    return {"key": key, "value": value, "unit": unit, "better": better, "note": note}


def by_name(results):
    return {r.name: r for r in results}


def stage_metrics(results, device_label):
    found = by_name(results)
    out = []
    if "hang" in found:
        fields = found["hang"].fields
        out.append(metric(device_label + " BCS blit hang recovery", int(fields.get("hang_test") == 1), "", "higher", "hang_test=%s" % fields.get("hang_test")))
        if hang_ms(fields) is not None:
            out.append(metric(device_label + " BCS hang watchdog ms", round(hang_ms(fields), 1), "ms", "lower", "submit to return incl. engine reset"))
    if "coh" in found:
        fields = found["coh"].fields
        out.append(metric(device_label + " coherence write", fields.get("coh_write", -1), "", "higher", "1 = engine write through the WB view seen without a flush"))
        out.append(metric(device_label + " coherence read", fields.get("coh_read", -1), "", "higher", "1 = engine read the CPU's dirty lines"))
    if "rcs" in found:
        fields = found["rcs"].fields
        out.append(metric(device_label + " RCS noop", int(found["rcs"].ok), "", "higher", "render engine E4b+E4c+E4d"))
        if hang_ms(fields, "rcs_hang_cycles") is not None:
            out.append(metric(device_label + " RCS hang watchdog ms", round(hang_ms(fields, "rcs_hang_cycles"), 1), "ms", "lower", "RCS submit to return incl. render reset"))
        if isinstance(fields.get("rcs_mocs"), int):
            out.append(metric(device_label + " RCS MOCS verified", fields["rcs_mocs"], "regs", "higher", "64 global + 32 L3CC"))
        if isinstance(fields.get("rcs_3d_status"), int):
            out.append(metric(device_label + " RCS 3D rect", int(fields["rcs_3d_status"] == 7), "", "higher",
                              "3d_status=%s bg=0x%x solid=0x%x blend=0x%x" % (fields.get("rcs_3d_status"),
                                                                              fields.get("rcs_px_bg", 0),
                                                                              fields.get("rcs_px_solid", 0),
                                                                              fields.get("rcs_px_blend", 0))))
    return out


def compose_metrics(results, device_label):
    out = []
    for name, label in (("base", "base"), ("comp_uc", "uc"), ("comp_wb", "wb")):
        result = by_name(results).get(name)
        avg = comp_us_avg(result.window) if result else None
        if avg is not None:
            out.append(metric("%s compose us avg %s" % (device_label, label), round(avg, 1), "us", "lower", "comp_us / comp_n over the window"))
    return out


def base_metrics(results, device_label):
    base = by_name(results).get("base")
    if base is None:
        return []
    out = []
    if base.window.get("cpu_pct") is not None:
        out.append(metric(device_label + " idle CPU", round(base.window["cpu_pct"], 1), "%", "lower", "mean of the newest sysmon rows"))
    if base.window.get("temp_c") is not None:
        out.append(metric(device_label + " temperature", base.window["temp_c"], "C", "lower", "hottest /proc/thermal zone"))
    if isinstance(base.fields.get("back_sync_cyc_avg"), int):
        out.append(metric(device_label + " back sync cyc avg", base.fields["back_sync_cyc_avg"], "cycles", "lower", "present flush"))
    return out


def collect(results, device_label):
    return stage_metrics(results, device_label) + compose_metrics(results, device_label) + base_metrics(results, device_label)


def write(out_dir, metrics):
    os.makedirs(out_dir, exist_ok=True)
    path = os.path.join(out_dir, "metrics.json")
    with open(path, "w") as handle:
        json.dump(metrics, handle, indent=1)
    return path


def calls(metrics):
    """One printable line per metric: the arguments of the project_metric tool call."""
    return ['project_metric project=%s key="%s" value=%s unit="%s" better=%s note="%s"'
            % (PROJECT, m["key"], m["value"], m["unit"], m["better"], m["note"]) for m in metrics]
