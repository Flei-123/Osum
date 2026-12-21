import argparse
import json
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from bridge import Bridge
from context import Context
from hwinv import save_inventory
from registry import load_all
from report import Report, fail


def run_device(device_id, selected, out_dir, active, timeout, inv_dir):
    bridge = Bridge(device_id)
    print("device %s" % device_id, flush=True)
    os.makedirs(out_dir, exist_ok=True)
    ctx = Context(bridge, active=active, timeout=timeout)
    ctx.prefetch([c for g in selected for c in g["commands"]])
    report = Report(device_id)
    for g in selected:
        try:
            report.extend(g["fn"](ctx))
        except Exception as e:
            report.extend([fail(g["name"], "check crashed", repr(e)[:120])])
    inv_meta = None
    if inv_dir and ctx.inventory:
        raw_inv, raw_drv, inv_data = ctx.inventory
        raw_p, json_p, _ = save_inventory(device_id, raw_inv, raw_drv, inv_dir)
        inv_meta = {"raw": raw_p, "json": json_p, "counts": inv_data["counts"]}
    elif ctx.inventory:
        inv_meta = {"counts": ctx.inventory[2]["counts"]}
    payload = report.write(out_dir, metrics=ctx.metrics or None, inventory=inv_meta)
    print("hw_walk: %s -> %s" % (report.summary(), out_dir), flush=True)
    return report.exit_code(), payload


def main():
    ap = argparse.ArgumentParser(description="Hardware walk through the paired bridge; works at the login screen.")
    ap.add_argument("--device", default="")
    ap.add_argument("--all-online", action="store_true", help="Run against every currently online paired device.")
    ap.add_argument("--allow-offline", action="store_true", help="Exit 0 with an empty JSON report when no device is online.")
    ap.add_argument("--out", default="")
    ap.add_argument("--json-out", default="", help="Write structured JSON report (single device or multi-device summary).")
    ap.add_argument("--inventory-dir", default="", help="Persist per-device lib/hwinv raw + JSON driver inventory here.")
    ap.add_argument("--groups", default="")
    ap.add_argument("--passive", action="store_true")
    ap.add_argument("--timeout", type=int, default=90)
    ap.add_argument("--list", action="store_true")
    args = ap.parse_args()
    groups = load_all()
    if args.list:
        for g in groups:
            print(g["name"], len(g["commands"]))
        return 0
    wanted = set(args.groups.split(",")) if args.groups else None
    selected = [g for g in groups if not wanted or g["name"] in wanted]
    stamp = time.strftime("%Y%m%d-%H%M%S")
    base_out = args.out or "/root/hwwalk-logs/" + stamp
    bridge = Bridge(args.device)

    if args.all_online:
        try:
            devices = bridge.online_devices()
        except RuntimeError as e:
            print("ABORT: %s -- nothing was sent." % e)
            return 0 if args.allow_offline else 3
        if not devices:
            print("hw_walk: no online devices")
            if args.json_out:
                os.makedirs(os.path.dirname(os.path.abspath(args.json_out)), exist_ok=True)
                with open(args.json_out, "w") as f:
                    json.dump({"time": time.strftime("%Y-%m-%d %H:%M:%S"), "devices": [], "fail_devices": 0}, f, indent=2)
                    f.write("\n")
            return 0 if args.allow_offline else 3
        rc_all = 0
        reports = []
        for dev_id in devices:
            rc, payload = run_device(dev_id, selected, os.path.join(base_out, dev_id),
                                     not args.passive, args.timeout, args.inventory_dir)
            if rc != 0:
                rc_all = 1
            reports.append(payload)
        if args.json_out:
            os.makedirs(os.path.dirname(os.path.abspath(args.json_out)), exist_ok=True)
            with open(args.json_out, "w") as f:
                json.dump({
                    "time": time.strftime("%Y-%m-%d %H:%M:%S"),
                    "groups": [g["name"] for g in selected],
                    "device_count": len(reports),
                    "fail_devices": sum(1 for r in reports if r.get("fail", 0) > 0),
                    "devices": reports,
                }, f, indent=2)
                f.write("\n")
        return rc_all

    try:
        bridge.pick_device(args.device)
    except RuntimeError as e:
        print("ABORT: %s -- nothing was sent." % e)
        return 0 if args.allow_offline else 3
    rc, payload = run_device(bridge.device, selected, base_out, not args.passive, args.timeout, args.inventory_dir)
    if args.json_out:
        os.makedirs(os.path.dirname(os.path.abspath(args.json_out)), exist_ok=True)
        with open(args.json_out, "w") as f:
            json.dump(payload, f, indent=2)
            f.write("\n")
    return rc


if __name__ == "__main__":
    sys.exit(main())
