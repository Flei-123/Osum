#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
# Source gate: Settings must send bool keys to settingsd as true/false. Digits give
# `bad_value ... must be true or false` and silently push every change into the file fallback.
import re, sys

SCHEMA = open("etc/settings.schema").read()
MOUSE = open("kernel/user/settings/setmouse.fi").read()
TP = open("kernel/user/settings/settp.fi").read()


def schema_types():
    return dict(re.findall(r"^setting (\S+) (int|bool|enum|string) ", SCHEMA, re.M))


def judge(mouse, tp):
    types, res = schema_types(), []
    keys = dict(re.findall(r'var (k_\w+): \[u8; \d+\] = "([\w.]+)\\0"', mouse))
    calls = re.findall(r"mouse_bus_set\(\(&(k_\w+)\[0 as usize\]\) as u64, \w+, (true|false)\)", mouse)
    res.append((len(calls) == 8, "mouse_store has 8 typed bus calls (%d)" % len(calls)))
    for k, flag in calls:
        want = types.get(keys.get(k, "")) == "bool"
        res.append(((flag == "true") == want, "%s sent as %s" % (keys.get(k), "bool" if want else "number")))
    res.append(("tp_v[(i) as usize], !tp_numeric(i))" in tp, "tp_store sends non-numeric rows as bool"))
    bk = re.search(r'tp_bk: \[u8; \d+\] = "(.*?)\\0\\0"', tp).group(1).split("\\0")
    numeric = [i for i, k in enumerate(bk) if types.get(k) == "int"]
    # Speed and the two swipe presets, then every option from sens on (zone, taps, custom map, cursor).
    res.append((numeric == [8, 9, 10] + list(range(16, len(bk))), "tp_numeric rows (speed, swipes, sens..cursor) match the int keys in the schema"))
    return res


def main():
    res = judge(MOUSE, TP)
    bad = sum(1 for c, _ in res if not c)
    for c, m in res:
        print("  %s  %s" % ("OK  " if c else "FAIL", m))
    doctored = {
        "natural sent as digits": MOUSE.replace("ms_nat, true)", "ms_nat, false)"),
        "speed sent as bool": MOUSE.replace("ms_speed, false)", "ms_speed, true)"),
    }
    for name, d in doctored.items():
        red = not all(c for c, _ in judge(d, TP))
        print("  %s  counter-proof red: %s" % ("OK  " if red else "FAIL", name))
        bad += 0 if red else 1
    print("SETTINGSTP-BOOL: %d failed" % bad)
    sys.exit(1 if bad else 0)


main()
