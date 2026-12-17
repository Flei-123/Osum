import argparse
import os
import sys
import tempfile

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
sys.path.insert(0, os.path.join(ROOT, "tools", "linuxapps", "lxstore"))
import mkpkgs

APP_FIELDS = {"name": "stubapp", "title": "Stub app", "summary": "Stub Linux app", "keys": "stub,linux", "category": "Tools",
              "icon": "terminal", "version": "1.0.0"}
RUNTIME_FIELDS = {"name": "linuxrt", "title": "Linux runtime", "summary": "Shared libraries for Linux apps", "keys": "linux,runtime",
                  "category": "System", "icon": "terminal", "version": "1.0.0"}
NEED_RUNTIME_FIELDS = dict(RUNTIME_FIELDS, name="needrt", title="Extra runtime", summary="Second runtime named by needs=")
NEED_APP_FIELDS = dict(APP_FIELDS, name="needapp", title="Needs app", summary="Linux app with an extra runtime")
NEED_RUNTIME_CONFIG = "kind=runtime\nproc=needrt\ncheck=/usr/lib/needrt.so\n"
NEED_APP_CONFIG = "exec=needapp\nproc=needapp\ncheck=/usr/bin/needapp\nneeds=needrt\n"
APP_CONFIG = "exec=stubapp one two\nproc=stubapp\ncheck=/usr/bin/stubapp\nenv=STUB_MARK=yes\n"


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--fixtures", required=True)
    parser.add_argument("--launcher", required=True)
    parser.add_argument("--out", required=True)
    parser.add_argument("--key", required=True)
    args = parser.parse_args()
    args.limit = mkpkgs.packsplit.DEFAULT_LIMIT
    os.makedirs(args.out)
    with tempfile.TemporaryDirectory() as work:
        mkpkgs.build_package(RUNTIME_FIELDS, mkpkgs.RUNTIME_CONFIG, [], os.path.join(args.fixtures, "linuxrt.tar"), args, work, args.out)
        mkpkgs.build_package(APP_FIELDS, APP_CONFIG, [mkpkgs.RUNTIME], os.path.join(args.fixtures, "stubapp.tar"), args, work, args.out)
        mkpkgs.build_package(NEED_RUNTIME_FIELDS, NEED_RUNTIME_CONFIG, [], os.path.join(args.fixtures, "needrt.tar"), args, work, args.out)
        mkpkgs.build_package(NEED_APP_FIELDS, NEED_APP_CONFIG, [mkpkgs.RUNTIME, "needrt"], os.path.join(args.fixtures, "needapp.tar"), args, work, args.out)
    mkpkgs.sign(args.out, args.key)


if __name__ == "__main__":
    main()
