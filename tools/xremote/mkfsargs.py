import os
import sys

PROVIDED_DIRS = {"store", "apps", "system"}
EXEC_MAGICS = (b"\x7fELF", b"#!")


def walk(root, top):
    for base, dirs, files in os.walk(os.path.join(root, top)):
        dirs.sort()
        yield os.path.relpath(base, root), sorted(files)


def is_executable(path):
    with open(path, "rb") as handle:
        head = handle.read(4)
    return any(head.startswith(magic) for magic in EXEC_MAGICS)


def store_owner(root, app_dir):
    for name in sorted(os.listdir(os.path.join(root, "store"))):
        candidate = os.path.join(root, "store", name, "INFO")
        if os.path.exists(candidate) and os.path.samefile(candidate, os.path.join(app_dir, "INFO")):
            return name
    raise SystemExit("mkfsargs: %s has no package record under store/" % app_dir)


def emit_tree(root, top, as_link_of=None):
    for rel_dir, files in walk(root, top):
        if rel_dir not in PROVIDED_DIRS:
            print("/%s/" % rel_dir)
        for name in files:
            rel = os.path.join(rel_dir, name)
            if as_link_of:
                print("/%s@/%s" % (rel, os.path.join(as_link_of, os.path.relpath(rel, top))))
                continue
            mode = "755" if is_executable(os.path.join(root, rel)) else "644"
            print("/%s=%s@%s" % (rel, os.path.join(root, rel), mode))


def main():
    root = sys.argv[1]
    emit_tree(root, "store")
    for app in sorted(os.listdir(os.path.join(root, "apps"))):
        app_top = os.path.join("apps", app)
        owner = store_owner(root, os.path.join(root, app_top))
        emit_tree(root, app_top, os.path.join("store", owner))
    emit_tree(root, "system")


main()
