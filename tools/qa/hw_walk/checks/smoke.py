# SPDX-License-Identifier: GPL-2.0-only
"""Mandatory real-hardware smoke test group (download+SHA256, HTTPS/Firefox, battery, display, WLAN, boot time, hwinv)."""
import hashlib
import os
import re
import time

from hwinv import driver_offers, parse_hwinv, summarize_inventory
from kv import as_int, merge_tokens
from registry import group
from report import fail, info, ok, verdict, warn

G = "smoke"
STORE_DIR = "/srv/store/osum/aktuell"
DL_FILE = "firefox.tar.part003"
DL_FALLBACK_SHA = "907907131780c1a8d142ff237e0bbcfffa120b58154bd677c8ce168a3ab843a8"
DL_MIN_BYTES = 16_000_000
DL_CMD = "/bin/ota fetch %s /tmp/smoke-16m.bin" % DL_FILE
HTTPS_FILE = "LISTING"
HTTPS_CMD = "/bin/ota fetch %s /tmp/smoke-https.txt" % HTTPS_FILE
XFX_CMD = "/bin/xfx status"
BAT_CMD = "/bin/cat /proc/battery"
GPU_CMD = "/bin/cat /proc/intelgpu"
WLAN_HEAD_CMD = "/bin/cat /proc/wlan"
WLAN_TAIL_CMD = "/bin/tail -n 25 /proc/wlan"
BOOTLOG_CMD = "/bin/cat /var/jarvis/boot.log"
HWINV_CMD = "/bin/hwinv"
DRIVERS_CMD = "/bin/cat /proc/drivers"
DRVFEED_CMD = "/bin/drvfeed list"
DRVFEED_REFRESH_CMD = "/bin/drvfeed refresh"
NO_CATALOG = "no catalog loaded"
BOOT_TS_RE = re.compile(r"^\[\s*(\d+)\]")


def _local_sha256(name, fallback=""):
    path = os.path.join(STORE_DIR, name)
    if not os.path.isfile(path):
        return fallback, 0
    h = hashlib.sha256()
    size = 0
    with open(path, "rb") as f:
        while True:
            chunk = f.read(65536)
            if not chunk:
                break
            h.update(chunk)
            size += len(chunk)
    return h.hexdigest(), size


def _parse_fetch(text):
    out = {}
    for line in (text or "").splitlines():
        if not line.startswith("fetch: "):
            continue
        rest = line[7:].strip()
        if rest == "verify OK":
            out["tls_verify"] = "ok"
        elif " " in rest:
            k, v = rest.split(" ", 1)
            out[k] = v.strip()
    return out


def _boot_time_s(boot_log):
    last_us = None
    for line in (boot_log or "").splitlines():
        m = BOOT_TS_RE.match(line)
        if m:
            last_us = int(m.group(1))
    return round(last_us / 1_000_000.0, 2) if last_us is not None else None


def _wlan_rssi(wlan_tail, wlan_head):
    for text in (wlan_tail, wlan_head):
        for line in (text or "").splitlines():
            if "diag: rxq" in line and "rssi=" in line:
                kv = merge_tokens(line)
                return as_int(kv.get("rssi"), default=None)
    return None


def _drvfeed_list(ctx):
    """`drvfeed list`; without a loaded catalog every device reads as "missing", so fetch it once first."""
    text = ctx.text(DRVFEED_CMD)
    if NO_CATALOG in text and ctx.active:
        ctx.bridge.run(DRVFEED_REFRESH_CMD, max(ctx.timeout, 90))
        reply = ctx.bridge.run(DRVFEED_CMD, ctx.timeout)
        text = reply.body if reply.done else text
    return text


def _driver_offer_lines(ctx, metrics):
    """Driverless devices: which have a matching store package (offer) and which have none (gap)."""
    text = _drvfeed_list(ctx)
    if NO_CATALOG in text:
        metrics["driver_offers"] = {"catalog": False}
        return [warn(G, "driver catalog", "not loaded (offline?), driverless devices cannot be matched")]
    offers, gaps = driver_offers(text)
    metrics["driver_offers"] = {"catalog": True, "offers": offers, "gaps": gaps}
    lines = [info(G, "driverless device offers", "%d with store package, %d without" % (len(offers), len(gaps)))]
    for row in offers:
        lines.append(info(G, "offer " + row["id"], "pkg=%s state=%s" % (row["pkg"], row["state"])))
    for row in gaps:
        lines.append(warn(G, "no package " + row["id"], "%s device has no driver and no store package" % row["bus"]))
    return lines


@group(
    G,
    # Note: DL_CMD (~16.3 MB) is intentionally NOT in prefetch so it does not compete with
    # quick /proc reads on the single-threaded device bridge and gets a generous timeout.
    commands=[BAT_CMD, GPU_CMD, WLAN_HEAD_CMD, WLAN_TAIL_CMD, BOOTLOG_CMD, XFX_CMD, HTTPS_CMD, HWINV_CMD, DRIVERS_CMD, DRVFEED_CMD],
)
def smoke(ctx):
    out = []
    metrics = {}

    # 1. Battery readable
    bat = merge_tokens(ctx.text(BAT_CMD))
    bat_ok = bat.get("present") == "1" and bat.get("valid") == "1" and 0 <= as_int(bat.get("percent"), -1) <= 100
    metrics["battery"] = {
        "present": bat.get("present"),
        "valid": bat.get("valid"),
        "percent": as_int(bat.get("percent"), -1),
        "state": bat.get("state"),
        "full": as_int(bat.get("full"), 0),
        "rem": as_int(bat.get("rem"), 0),
        "source": bat.get("source"),
    }
    out.append(verdict(G, "battery readable", bat_ok,
                       "present=%s valid=%s percent=%s%% state=%s" % (
                           bat.get("present"), bat.get("valid"), bat.get("percent"), bat.get("state"))))

    # 2. Display mode (intelgpu primary, hwinv gpu fallback for non-Intel systems)
    gpu = merge_tokens(ctx.text(GPU_CMD))
    w = as_int(gpu.get("pipesrc_w"), 0)
    h = as_int(gpu.get("pipesrc_h"), 0)
    if (w == 0 or h == 0) and "x" in gpu.get("mode", ""):
        parts = gpu["mode"].split("x", 1)
        w, h = as_int(parts[0], 0), as_int(parts[1], 0)
    refresh_mhz = as_int(gpu.get("refresh_mhz"), 0)
    inv_map = parse_hwinv(ctx.text(HWINV_CMD))
    disp_ok = (w > 0 and h > 0) or (inv_map.get("gpu", "none") != "none")
    metrics["display"] = {
        "width": w,
        "height": h,
        "refresh_hz": round(refresh_mhz / 1000.0, 2) if refresh_mhz else None,
        "gpu": inv_map.get("gpu", gpu.get("device", "unknown")),
    }
    out.append(verdict(G, "display mode", disp_ok,
                       "%dx%d @ %.2f Hz (gpu=%s)" % (w, h, refresh_mhz / 1000.0, metrics["display"]["gpu"])))

    # 3. WLAN signal
    wlan_head = ctx.text(WLAN_HEAD_CMD)
    wlan_tail = ctx.text(WLAN_TAIL_CMD)
    wlan_kv = merge_tokens(wlan_head)
    rssi = _wlan_rssi(wlan_tail, wlan_head)
    wlan_ready = wlan_kv.get("phase") == "ready" or "auto=up" in wlan_head or "auto=up" in wlan_tail
    wlan_ok = wlan_ready and rssi is not None and -100 <= rssi <= -10
    metrics["wlan"] = {
        "phase": wlan_kv.get("phase"),
        "rssi_dbm": rssi,
        "driver_bound": "driver=bound" in wlan_head or "driver=bound" in wlan_tail,
    }
    out.append(verdict(G, "wlan signal", wlan_ok,
                       "phase=%s rssi=%s dBm" % (wlan_kv.get("phase"), rssi)))

    # 4. Boot time from /var/jarvis/boot.log
    boot_log = ctx.text(BOOTLOG_CMD)
    boot_s = _boot_time_s(boot_log)
    boot_ok = boot_s is not None and 0.0 < boot_s < 300.0
    metrics["boot_time_s"] = boot_s
    out.append(verdict(G, "boot time from log", boot_ok,
                       "%.2f s (%d bytes)" % (boot_s or 0.0, len(boot_log))))

    # 5. HTTPS page/listing fetch (+ Firefox status; headless Firefox needs a GUI session)
    xfx_text = ctx.text(XFX_CMD).strip()
    https_info = _parse_fetch(ctx.text(HTTPS_CMD))
    exp_https_sha, _ = _local_sha256(HTTPS_FILE)
    https_sha = https_info.get("bodysha", "")
    https_bytes = as_int(https_info.get("body"), 0)
    https_ok = (https_info.get("code") == "200" and https_info.get("tls_verify") == "ok"
                and https_bytes > 0 and (not exp_https_sha or https_sha == exp_https_sha))
    metrics["https"] = {
        "method": "ota-fetch-tls",
        "firefox_status": xfx_text or "unavailable",
        "code": https_info.get("code"),
        "tls_verify": https_info.get("tls_verify"),
        "bytes": https_bytes,
        "sha256": https_sha,
    }
    out.append(verdict(G, "https fetch", https_ok,
                       "code=%s tls=%s bytes=%d (%s)" % (
                           https_info.get("code"), https_info.get("tls_verify"), https_bytes, xfx_text or "xfx n/a")))

    # 6. 16.5 MB download with SHA256 verification (sequential, generous timeout)
    t0 = time.time()
    dl_reply = ctx.bridge.run(DL_CMD, max(ctx.timeout, 240))
    elapsed = max(time.time() - t0, 0.01)
    dl_info = _parse_fetch(dl_reply.body if dl_reply.done else "")
    dl_bytes = as_int(dl_info.get("body"), 0)
    dl_sha = dl_info.get("bodysha", "")
    exp_sha, _ = _local_sha256(DL_FILE, DL_FALLBACK_SHA)
    mbps = round((dl_bytes * 8.0) / (elapsed * 1_000_000.0), 2) if dl_bytes else 0.0
    dl_ok = (dl_reply.done and dl_info.get("code") == "200"
             and dl_bytes >= DL_MIN_BYTES and dl_sha == exp_sha)
    metrics["download_16mb"] = {
        "file": DL_FILE,
        "bytes": dl_bytes,
        "sha256": dl_sha,
        "expected_sha256": exp_sha,
        "sha256_match": dl_sha == exp_sha,
        "elapsed_s": round(elapsed, 2),
        "mbps": mbps,
    }
    out.append(verdict(G, "download 16.5 MB + sha256", dl_ok,
                       "%d B in %.1f s (%.2f Mbit/s) sha=%s match=%s" % (
                           dl_bytes, elapsed, mbps, dl_sha[:12], dl_sha == exp_sha)))

    # Attach structured metrics + hwinv inventory for JSON reporting
    inv = summarize_inventory(getattr(ctx.bridge, "device", "unknown"), ctx.text(HWINV_CMD), ctx.text(DRIVERS_CMD))
    metrics["hwinv_counts"] = inv["counts"]
    ctx.metrics[G] = metrics
    ctx.inventory = (ctx.text(HWINV_CMD), ctx.text(DRIVERS_CMD), inv)
    out.append(info(G, "hwinv unbound devices",
                    "pci=%d/%d unbound, usb=%d/%d unbound" % (
                        inv["counts"]["pci_unbound"], inv["counts"]["pci_total"],
                        inv["counts"]["usb_unbound"], inv["counts"]["usb_total"])))
    out.extend(_driver_offer_lines(ctx, metrics))
    return out
