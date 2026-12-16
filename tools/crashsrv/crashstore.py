# SPDX-License-Identifier: GPL-2.0-only
"""Parse, deduplicate and store Osum crash reports sent by crashd."""
import datetime
import hashlib
import json
import os
import re

MAGIC = "osum-crash 1"
MAX_BYTES = 64 * 1024
MAX_SIGNATURES_PER_DEVICE = 500
TOP_FRAMES = 5
HEADER_KEYS = ("device", "model", "build", "kind", "file")


class BadReport(ValueError):
    pass


def safe_name(text, limit=64):
    cleaned = re.sub(r"[^A-Za-z0-9._-]", "", text or "").strip(".-")
    return cleaned[:limit] or "unknown"


def parse(raw):
    if len(raw) > MAX_BYTES:
        raise BadReport("report too large")
    text = raw.decode("utf-8", "replace")
    head, sep, body = text.partition("\n---\n")
    lines = head.split("\n")
    if not sep or lines[0].strip() != MAGIC:
        raise BadReport("not an osum crash report")
    fields = {}
    for line in lines[1:]:
        key, _, value = line.partition(": ")
        if key in HEADER_KEYS:
            fields[key] = value.strip()[:200]
    fields["device"] = safe_name(fields.get("device", "").lower())
    fields["kind"] = safe_name(fields.get("kind", ""), 16)
    return fields, body


def symbol(entry):
    return re.sub(r"\+0x[0-9a-fA-F]+.*$", "", entry.strip())


def frames(body):
    out = []
    for line in body.split("\n"):
        match = re.match(r"\s*#\d+\s+(.*)$", line)
        if match:
            out.append(symbol(match.group(1)))
        if len(out) == TOP_FRAMES:
            break
    return out


def first_value(body, prefix):
    for line in body.split("\n"):
        if line.startswith(prefix):
            return line[len(prefix):].strip()
    return ""


def summarize(fields, body):
    rip = symbol(first_value(body, "rip ").split("  ")[0])
    return {
        "kind": fields["kind"],
        "prog": first_value(body, "prog:"),
        "rip": rip,
        "frames": frames(body),
    }


def signature(summary):
    key = "|".join([summary["kind"], summary["prog"], summary["rip"]] + summary["frames"])
    return hashlib.sha256(key.encode()).hexdigest()[:16]


def load_meta(path):
    try:
        with open(path) as f:
            return json.load(f)
    except (OSError, ValueError):
        return None


def write_text(path, text):
    with open(path, "w") as f:
        f.write(text)


def new_meta(sig, fields, summary, now):
    meta = {"signature": sig, "count": 0, "first_seen": now}
    meta.update(summary)
    meta.update({k: fields.get(k, "") for k in ("model", "build")})
    return meta


def store(root, raw, now=None):
    fields, body = parse(raw)
    now = now or datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    summary = summarize(fields, body)
    sig = signature(summary)
    device_dir = os.path.join(root, fields["device"])
    sig_dir = os.path.join(device_dir, sig)
    is_new = not os.path.isdir(sig_dir)
    if is_new and os.path.isdir(device_dir) and len(os.listdir(device_dir)) >= MAX_SIGNATURES_PER_DEVICE:
        raise BadReport("too many distinct crashes for this device")
    os.makedirs(sig_dir, exist_ok=True)
    text = raw.decode("utf-8", "replace")
    meta = load_meta(os.path.join(sig_dir, "meta.json")) or new_meta(sig, fields, summary, now)
    if is_new:
        write_text(os.path.join(sig_dir, "first.txt"), text)
    write_text(os.path.join(sig_dir, "last.txt"), text)
    meta.update({"count": meta["count"] + 1, "last_seen": now, "build": fields.get("build", "")})
    write_text(os.path.join(sig_dir, "meta.json"), json.dumps(meta, indent=1))
    entry = {"time": now, "device": fields["device"], "signature": sig, "new": is_new,
             "kind": fields["kind"], "file": fields.get("file", "")}
    with open(os.path.join(root, "index.jsonl"), "a") as f:
        f.write(json.dumps(entry) + "\n")
    return fields["device"], sig, is_new
