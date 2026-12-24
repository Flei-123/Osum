#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Download Mojang's own Java runtime and LWJGL libraries for the latest release.

  fetch_mojang.py OUT      OUT/jre, OUT/libraries, OUT/version.json

Only Mojang's public version manifest and runtime index are used, every file is checked against the
SHA-1 listed there. Nothing fetched here may be committed or republished.
"""
import hashlib
import json
import os
import sys
import urllib.request

VERSION_MANIFEST = "https://piston-meta.mojang.com/mc/game/version_manifest_v2.json"
RUNTIME_INDEX = ("https://launchermeta.mojang.com/v1/products/java-runtime/"
                 "2ec0cc96c44e5a76b9c8b7c39df7210883d12871/all.json")
TIMEOUT_S = 60


def get(url, sha1=None):
    data = urllib.request.urlopen(url, timeout=TIMEOUT_S).read()
    if sha1 and hashlib.sha1(data).hexdigest() != sha1:
        raise SystemExit("hash mismatch: " + url)
    return data


def safe_path(root, rel):
    path = os.path.normpath(os.path.join(root, rel))
    if not path.startswith(os.path.normpath(root) + os.sep):
        raise SystemExit("unsafe path: " + rel)
    return path


def save(download, path):
    if os.path.exists(path):
        with open(path, "rb") as handle:
            if hashlib.sha1(handle.read()).hexdigest() == download["sha1"]:
                return
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as handle:
        handle.write(get(download["url"], download["sha1"]))


def latest_release():
    manifest = json.loads(get(VERSION_MANIFEST))
    release = manifest["latest"]["release"]
    entry = next(v for v in manifest["versions"] if v["id"] == release)
    return json.loads(get(entry["url"], entry["sha1"]))


def fetch_libraries(version, out):
    for library in version["libraries"]:
        name = library["name"]
        if "lwjgl" in name and ("natives" not in name or name.endswith(":natives-linux")):
            artifact = library["downloads"]["artifact"]
            save(artifact, safe_path(out, os.path.basename(artifact["path"])))


def fetch_runtime(component, out):
    runtime = json.loads(get(RUNTIME_INDEX))["linux"][component][0]
    manifest = runtime["manifest"]
    files = json.loads(get(manifest["url"], manifest["sha1"]))["files"]
    for rel, meta in files.items():
        path = safe_path(out, rel)
        if meta["type"] == "directory":
            os.makedirs(path, exist_ok=True)
        elif meta["type"] == "file":
            save(meta["downloads"]["raw"], path)
            if meta.get("executable"):
                os.chmod(path, 0o755)
    # Links come last so their targets already exist; only relative targets inside the tree are taken.
    for rel, meta in files.items():
        if meta["type"] == "link":
            path = safe_path(out, rel)
            safe_path(out, os.path.join(os.path.dirname(rel), meta["target"]))
            if not os.path.lexists(path):
                os.symlink(meta["target"], path)
    return runtime["version"]["name"]


def main(argv):
    if len(argv) != 1:
        raise SystemExit(__doc__)
    out = os.path.abspath(argv[0])
    os.makedirs(out, exist_ok=True)
    version = latest_release()
    with open(os.path.join(out, "version.json"), "w", encoding="utf-8") as handle:
        json.dump(version, handle)
    fetch_libraries(version, os.path.join(out, "libraries"))
    component = version["javaVersion"]["component"]
    runtime = fetch_runtime(component, os.path.join(out, "jre"))
    print("minecraft %s, java runtime %s %s" % (version["id"], component, runtime))


if __name__ == "__main__":
    main(sys.argv[1:])
