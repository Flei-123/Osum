import argparse
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
DEFAULT_SOURCE = os.path.join(HERE, "catalog-meta.json")
DEFAULT_TARGET = "/root/orientstore/werkzeug/unified_meta.json"
DEFAULT_COMPAT = "/root/orientstore/werkzeug/compat.json"


def load(path):
    with open(path, encoding="utf-8") as handle:
        return json.load(handle)


def save(path, document):
    tmp = path + ".merge.tmp"
    with open(tmp, "w", encoding="utf-8") as handle:
        handle.write(json.dumps(document, indent=2, ensure_ascii=False) + "\n")
    os.replace(tmp, path)


def merge(target, entries):
    """Adds only what is missing: what is already live may have been edited by hand."""
    added = [app_id for app_id in entries if app_id not in target["apps"]]
    for app_id in added:
        target["apps"][app_id] = entries[app_id]
    return added


def merge_file(path, entries, dry):
    target = load(path)
    added = merge(target, entries)
    if added and not dry:
        save(path, target)
    print("%s: added %d: %s" % (os.path.basename(path), len(added), " ".join(added)))


def main(argv):
    parser = argparse.ArgumentParser()
    parser.add_argument("--source", default=DEFAULT_SOURCE)
    parser.add_argument("--target", default=DEFAULT_TARGET)
    parser.add_argument("--compat", default=DEFAULT_COMPAT)
    parser.add_argument("--dry", action="store_true")
    args = parser.parse_args(argv)
    source = load(args.source)
    merge_file(args.target, source["apps"], args.dry)
    merge_file(args.compat, source.get("compat", {}), args.dry)


if __name__ == "__main__":
    main(sys.argv[1:])
