import os
import sys


def rows(path, sep):
    out = []
    for line in open(path, encoding="utf-8"):
        line = line.rstrip("\n")
        if line and not line.startswith("#"):
            out.append(line.split(sep))
    return out


def base_programs(root):
    owners = {}
    apps = os.path.join(root, "assets/apps")
    for bundle in sorted(os.listdir(apps)):
        start = os.path.join(apps, bundle, "start.txt")
        if not bundle.endswith(".osp") or not os.path.isfile(start):
            continue
        for line in open(start, encoding="utf-8"):
            if line.startswith("/bin/"):
                owners.setdefault(line.strip()[5:], []).append(bundle[:-4])
    return owners


def dev_programs(root):
    path = os.path.join(root, "tools/usbimg/devparts.conf")
    return {l.split()[1] for l in open(path, encoding="utf-8") if l.startswith("prog ")}


def package_problems(root, tab):
    owners = base_programs(root)
    dev = dev_programs(root)
    seen = set()
    for row in rows(tab, "|"):
        name, program = row[0], row[1]
        if name in seen:
            yield "duplicate package name %s" % name
        seen.add(name)
        twins = [b for b in owners.get(program, []) if b != name]
        if twins and name not in owners.get(program, []):
            yield "package %s runs /bin/%s which base bundle %s already ships" % (name, program, twins[0])
        if program in dev or name in dev:
            yield "package %s is a dev profile program" % name
    return


NOT_STORE_APPS = {
    "nedit": "internal twin of the editor",
    "linuxrt": "runtime dependency of the Linux apps",
    "mesa-virgl": "GPU runtime of the Linux apps",
    "runtime-glibc-debian13": "glibc runtime of foreign Linux apps",
    "zip": "command line tool",
    "edit": "command line tool",
    "massren": "command line tool",
    "top": "command line tool",
    "netview": "command line tool",
    "netmon": "command line tool",
    "themetest": "test tool",
    "widgetdemo": "demo tool",
    "run": "system part",
    "osk": "system part",
    "launcher": "system part",
    "welcome": "system part",
    "lock": "system part",
    "widgets": "system part",
    "installer": "system part",
}
RETIRED_PACKAGES = {"top", "netview", "netmon"}
LINUX_APPS = "tools/linuxapps/store-apps.tsv"
LINUX_RUNTIMES = {"linuxrt", "mesa-virgl", "runtime-glibc-debian13"}
LAUNCHER_PACKAGES = {"firefox"}
STORE_CATEGORIES = {"System", "Productivity", "Media", "Internet", "Tools", "Development"}


def catalog_problems(root, tab, view):
    console = {r[0] for r in rows(tab, "|") if len(r) > 6 and r[6] == "konsole"}
    for row in rows(view, "\t"):
        if row[0] != "A":
            continue
        short = row[1].rsplit(".", 1)[-1]
        if short in console:
            yield "catalog shows console tool %s in the app grid" % short
        if short in NOT_STORE_APPS:
            yield "catalog shows %s (%s) in the app grid" % (short, NOT_STORE_APPS[short])


def linux_app_names(root):
    path = os.path.join(root, LINUX_APPS)
    if not os.path.isfile(path):
        return set()
    return {r[0] for r in rows(path, "\t")} | LINUX_RUNTIMES | LAUNCHER_PACKAGES


def linux_app_problems(root):
    path = os.path.join(root, LINUX_APPS)
    if not os.path.isfile(path):
        return
    for r in rows(path, "\t"):
        if len(r) < 7 or not r[6].strip():
            yield "linux app %s has no launch command" % r[0]
        if r[3] not in STORE_CATEGORIES:
            yield "linux app %s has unknown category %s" % (r[0], r[3])


V_KIND, V_VERSION, V_SOURCE = 2, 4, 7
OPK_SOURCE = "opk:"


def catalog_package_names(feed):
    # Store-only packages (not in apps.tab) are legitimate feed members when the signed catalog lists them.
    view = os.path.join(feed, "apps.tsv")
    if not os.path.isfile(view):
        return set()
    return {r[V_SOURCE][len(OPK_SOURCE):] for r in rows(view, "\t")
            if r[0] == "V" and len(r) > V_SOURCE and r[V_SOURCE].startswith(OPK_SOURCE)}


def feed_problems(tab, feed, root=""):
    packages = {r[0] for r in rows(tab, "|")} | linux_app_names(root) | catalog_package_names(feed)
    index = [r[0] for r in rows(os.path.join(feed, "INDEX"), "\t")]
    for name in index:
        if name not in packages and name not in RETIRED_PACKAGES:
            yield "feed package %s is not in apps.tab" % name
    view = os.path.join(feed, "apps.tsv")
    titles = {}
    if os.path.isfile(view):
        for row in rows(view, "\t"):
            if row[0] == "A":
                key = row[3].strip().lower()
                if key in titles:
                    yield "catalog shows %s and %s under the same name %s" % (titles[key], row[1], row[3])
                titles[key] = row[1]
    yield from offered_version_problems(feed, {r[0]: r[1] for r in rows(os.path.join(feed, "INDEX"), "\t")})


def offered_version_problems(feed, index_versions):
    # Devices install from the signed INDEX, not from apps.tsv: a catalog version the INDEX does not
    # carry is shown in the Store but never offered as an update (certus 0.86.1, 12.12.).
    view = os.path.join(feed, "apps.tsv")
    if not os.path.isfile(view):
        return
    for row in rows(view, "\t"):
        if row[0] != "V" or len(row) <= V_SOURCE or row[V_KIND] != "opk" or not row[V_SOURCE].startswith(OPK_SOURCE):
            continue
        name = row[V_SOURCE][len(OPK_SOURCE):]
        have = index_versions.get(name)
        if have is None:
            yield "catalog offers %s %s but the device feed INDEX has no package %s" % (row[1], row[V_VERSION], name)
        elif have != row[V_VERSION]:
            yield "catalog offers %s %s but the device feed INDEX has %s %s" % (row[1], row[V_VERSION], name, have)


def main(argv):
    root, tab = argv[0], argv[1]
    feed = argv[2] if len(argv) > 2 else ""
    problems = list(package_problems(root, tab)) + list(linux_app_problems(root))
    if feed:
        problems += list(feed_problems(tab, feed, root))
        view = os.path.join(feed, "apps.tsv")
        if os.path.isfile(view):
            problems += list(catalog_problems(root, tab, view))
    for p in problems:
        print("PROBLEM " + p)
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
