import hashlib
import os

import opkfile

SYSTEM_PACKAGE = "system-base"
KERNEL_PATH = "boot/osum.mb"
INFO_KEYS = {"name": "titel", "info": "info", "keys": "keys", "version": "version", "id": "id", "abi": "abi"}


def read_kv(path):
    values = {}
    with open(path) as handle:
        for line in handle:
            line = line.strip()
            if line and not line.startswith("#") and "=" in line:
                key, _, value = line.partition("=")
                values[key.strip()] = value.strip()
    return values


def from_bundle(bundle_dir):
    base = os.path.basename(os.path.normpath(bundle_dir))
    name = base[:-4] if base.endswith(".osp") else base
    info = read_kv(os.path.join(bundle_dir, "INFO")) if os.path.isfile(os.path.join(bundle_dir, "INFO")) else {}
    meta = {"name": name, "type": "app", "version": info.get("version", "1.0.0")}
    for source, target in INFO_KEYS.items():
        if source in info and target not in meta:
            meta[target] = info[source]
    if os.path.isfile(os.path.join(bundle_dir, "STORE_ONLY")):
        meta["storeonly"] = "1"
    return meta, opkfile.archive_from_dir(bundle_dir)


def from_driver(driver_dir):
    inf = read_kv(os.path.join(driver_dir, "driver.inf"))
    meta = {
        "name": inf["name"],
        "type": "driver",
        "version": inf["version"],
        "abi": inf["abi"],
        "module": inf["module"],
    }
    if "rank" in inf:
        meta["rank"] = inf["rank"]
    return meta, opkfile.archive_from_dir(driver_dir)


def parse_listing(text):
    kernel = None
    files = []
    for line in text.split("\n"):
        cols = line.split("\t")
        if cols[0] == "sysfile" and cols[1] == "kernel":
            kernel = {"sha256": cols[2], "size": int(cols[3]), "server": cols[4]}
        if cols[0] == "sysfile" and cols[1] == "file":
            files.append({"sha256": cols[2], "size": int(cols[3]), "server": cols[4], "name": cols[5]})
    return kernel, files


def read_checked(path, expected):
    with open(path, "rb") as handle:
        data = handle.read()
    if hashlib.sha256(data).hexdigest() != expected:
        raise opkfile.OpkError("hash mismatch for " + path)
    return data


def from_system_feed(feed_dir, abi, version):
    with open(os.path.join(feed_dir, "LISTING")) as handle:
        kernel, files = parse_listing(handle.read())
    entries = [("bin", opkfile.KIND_DIR, 0o755, b"")]
    for item in files:
        data = read_checked(os.path.join(feed_dir, item["server"]), item["sha256"])
        entries.append(("bin/" + item["name"], opkfile.KIND_FILE, 0o755, data))
    if kernel:
        data = read_checked(os.path.join(feed_dir, kernel["server"]), kernel["sha256"])
        entries.append(("boot", opkfile.KIND_DIR, 0o755, b""))
        entries.append((KERNEL_PATH, opkfile.KIND_FILE, 0o644, data))
    meta = {"name": SYSTEM_PACKAGE, "type": "system", "version": str(version), "abi": str(abi)}
    return meta, entries


def parse_catalog(text):
    apps = {}
    for line in text.split("\n"):
        cols = line.split("\t")
        if cols[0] == "A" and len(cols) > 5:
            apps[cols[1]] = {"title_de": cols[2], "title_en": cols[3], "category": cols[4], "author": cols[5]}
    return apps
