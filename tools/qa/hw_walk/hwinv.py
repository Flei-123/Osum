# SPDX-License-Identifier: GPL-2.0-only
"""Hardware inventory (lib/hwinv + /proc/drivers) parser and per-device persistence."""
import json
import os
import time


def parse_hwinv(text):
    """Extract `hwinv: key=value` summary lines from /bin/hwinv output."""
    out = {}
    for line in (text or "").splitlines():
        if line.startswith("hwinv: ") and "=" in line:
            key, val = line[7:].split("=", 1)
            out.setdefault(key.strip(), val.strip())
    return out


def _strip_hex(token):
    return token.replace("0x", "").lower()


def parse_drivers_devices(text):
    """Parse `# devices:` rows from /proc/drivers into bound and unbound PCI/USB/ACPI entries."""
    in_devices = False
    devices = []
    for raw in (text or "").splitlines():
        line = raw.strip()
        if line.startswith("# devices"):
            in_devices = True
            continue
        if not in_devices or not line:
            continue
        if line.startswith("#"):
            break
        parts = line.split()
        bus = parts[0]
        if bus not in ("pci", "usb", "acpi"):
            continue
        kv = {}
        for tok in parts[1:]:
            if "=" in tok:
                k, v = tok.split("=", 1)
                kv[k] = v
        if bus == "pci" and len(parts) >= 3:
            entry = {
                "bus": "pci",
                "bdf": _strip_hex(parts[1]),
                "id": _strip_hex(parts[2]),
                "sub": _strip_hex(kv.get("sub", "")),
                "class": _strip_hex(kv.get("class", "")),
                "driver": kv.get("drv", "none"),
                "source": kv.get("src", "none"),
                "bind": kv.get("bind", "-"),
            }
        elif len(parts) >= 2:
            entry = {
                "bus": bus,
                "id": _strip_hex(parts[1]),
                "class": _strip_hex(kv.get("class", "")),
                "driver": kv.get("drv", "none"),
                "source": kv.get("src", "none"),
                "bind": kv.get("bind", "-"),
            }
        else:
            continue
        entry["bound"] = entry["driver"] not in ("", "none", "-")
        devices.append(entry)
    return devices


def parse_drvfeed_list(text):
    """Parse `/bin/drvfeed list` rows: `dev <bus> <id> drv=<d> state=<s> [pkg=<p> ver=<v> tier=<t> size=<n>]`."""
    rows = []
    for line in (text or "").splitlines():
        parts = line.split()
        if len(parts) < 3 or parts[0] != "dev":
            continue
        kv = dict(tok.split("=", 1) for tok in parts[3:] if "=" in tok)
        rows.append({"bus": parts[1], "id": _strip_hex(parts[2]), "driver": kv.get("drv", "none"),
                     "state": kv.get("state", "missing"), "pkg": kv.get("pkg", "")})
    return rows


def driver_offers(drvfeed_text):
    """Split feed rows of driverless devices into offers (a store package matches) and gaps (none does)."""
    unbound = [r for r in parse_drvfeed_list(drvfeed_text) if r["driver"] in ("", "none", "-")]
    offers = [r for r in unbound if r["state"] in ("available", "pending", "blocked") and r["pkg"]]
    gaps = [r for r in unbound if r["state"] == "missing" or not r["pkg"]]
    return offers, gaps


def summarize_inventory(device_id, hwinv_text, drivers_text):
    """Build a structured inventory summary highlighting unbound PCI/USB devices."""
    summary = parse_hwinv(hwinv_text)
    devices = parse_drivers_devices(drivers_text)
    pci = [d for d in devices if d["bus"] == "pci"]
    usb = [d for d in devices if d["bus"] == "usb"]
    pci_unbound = [d for d in pci if not d["bound"]]
    usb_unbound = [d for d in usb if not d["bound"]]
    return {
        "device": device_id,
        "captured_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "summary": summary,
        "counts": {
            "pci_total": len(pci),
            "pci_bound": len(pci) - len(pci_unbound),
            "pci_unbound": len(pci_unbound),
            "usb_total": len(usb),
            "usb_bound": len(usb) - len(usb_unbound),
            "usb_unbound": len(usb_unbound),
        },
        "unbound_pci": pci_unbound,
        "unbound_usb": usb_unbound,
        "devices": devices,
    }


def save_inventory(device_id, hwinv_text, drivers_text, inv_dir):
    """Persist raw lib/hwinv output and parsed JSON driver inventory for a device."""
    os.makedirs(inv_dir, exist_ok=True)
    safe = "".join(c if c.isalnum() or c in "-_." else "_" for c in device_id)
    raw_path = os.path.join(inv_dir, safe + ".hwinv.txt")
    json_path = os.path.join(inv_dir, safe + ".json")
    with open(raw_path, "w") as f:
        f.write(hwinv_text or "")
    data = summarize_inventory(device_id, hwinv_text, drivers_text)
    with open(json_path, "w") as f:
        json.dump(data, f, indent=2)
        f.write("\n")
    return raw_path, json_path, data
