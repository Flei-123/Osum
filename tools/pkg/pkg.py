import argparse
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import convert
import feed
import keys
import manifest
import opkfile
import publish

SOURCES = {
    "bundle": lambda args: convert.from_bundle(args.source),
    "driver": lambda args: convert.from_driver(args.source),
    "system": lambda args: convert.from_system_feed(args.source, args.abi, args.version),
}


def cmd_keygen(args):
    keys.new_seed(args.seed)
    print(keys.public_key(keys.read_seed(args.seed)).hex())


def cmd_convert(args):
    meta, entries = SOURCES[args.kind](args)
    print(feed.write_package(args.feed, meta, entries, keys.read_seed(args.seed)))


def cmd_index(args):
    print(feed.write_index(args.feed, keys.read_seed(args.seed)))


def cmd_verify(args):
    public = keys.public_key(keys.read_seed(args.seed))
    problems = feed.verify_feed(args.feed, public)
    for problem in problems:
        print("FAIL " + problem)
    return 1 if problems else 0


def cmd_publish(args):
    added, saved = publish.publish(args.source, args.root, args.channel, keys.read_seed(args.seed), args.apply)
    for name in added:
        print(("published " if args.apply else "would publish ") + name)
    if saved:
        print("backup " + saved)


def cmd_rollback(args):
    print("restored " + publish.rollback(args.root, args.channel))


def cmd_show(args):
    meta, entries = opkfile.read(args.package)
    print("type " + manifest.package_type(meta))
    print("target " + manifest.install_target(meta))
    for name in manifest.file_names(entries):
        print("file " + name)


def build_parser():
    parser = argparse.ArgumentParser(prog="pkg")
    sub = parser.add_subparsers(dest="command", required=True)
    keygen = sub.add_parser("keygen")
    keygen.add_argument("seed")
    keygen.set_defaults(run=cmd_keygen)
    conv = sub.add_parser("convert")
    conv.add_argument("kind", choices=sorted(SOURCES))
    conv.add_argument("source")
    conv.add_argument("--feed", required=True)
    conv.add_argument("--seed", required=True)
    conv.add_argument("--abi", default="1")
    conv.add_argument("--version", default="1")
    conv.set_defaults(run=cmd_convert)
    index = sub.add_parser("index")
    index.add_argument("feed")
    index.add_argument("--seed", required=True)
    index.set_defaults(run=cmd_index)
    verify = sub.add_parser("verify")
    verify.add_argument("feed")
    verify.add_argument("--seed", required=True)
    verify.set_defaults(run=cmd_verify)
    pub = sub.add_parser("publish")
    pub.add_argument("source")
    pub.add_argument("--channel", required=True, choices=manifest.CHANNELS)
    pub.add_argument("--root", required=True)
    pub.add_argument("--seed", required=True)
    pub.add_argument("--apply", action="store_true")
    pub.set_defaults(run=cmd_publish)
    back = sub.add_parser("rollback")
    back.add_argument("--channel", required=True, choices=manifest.CHANNELS)
    back.add_argument("--root", required=True)
    back.set_defaults(run=cmd_rollback)
    show = sub.add_parser("show")
    show.add_argument("package")
    show.set_defaults(run=cmd_show)
    return parser


def main():
    args = build_parser().parse_args()
    try:
        return args.run(args) or 0
    except publish.PublishError as error:
        print("FAIL " + str(error))
        return 1


if __name__ == "__main__":
    sys.exit(main())
