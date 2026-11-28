import re

TYPES = ("app", "driver", "system", "theme")
DEFAULT_TYPE = "app"
CHANNELS = ("stable", "dev", "hp", "dell")
RESERVED_NAMES = ("account", "app", "arch", "kernel", "pref", "setting", "source")
NAME_RE = re.compile(r"^[a-z0-9][a-z0-9._-]{0,62}$")
DRIVER_FILES = ("driver.inf", "driver.inf.sig")
SYSTEM_ROOTS = ("bin/", "boot/", "etc/")


def package_type(meta):
    return meta.get("type", DEFAULT_TYPE)


def file_names(entries):
    return [name for name, kind, _, _ in entries if kind != 100]


def check_common(meta, errors):
    name = meta.get("name", "")
    if not NAME_RE.match(name):
        errors.append("bad name")
    if name in RESERVED_NAMES:
        errors.append("reserved name")
    if not meta.get("version"):
        errors.append("missing version")
    if package_type(meta) not in TYPES:
        errors.append("unknown type")


def check_driver(meta, entries, errors):
    names = file_names(entries)
    for required in DRIVER_FILES:
        if required not in names:
            errors.append("driver package lacks " + required)
    module = meta.get("module", "")
    if not module or module not in names:
        errors.append("driver package lacks its module file")


def check_system(meta, entries, errors):
    if not meta.get("abi", "").isdigit():
        errors.append("system package needs a numeric abi")
    for name in file_names(entries):
        if not name.startswith(SYSTEM_ROOTS):
            errors.append("system file outside bin/ boot/ etc/: " + name)


def check_theme(meta, entries, errors):
    if not file_names(entries):
        errors.append("theme package has no files")


CHECKS = {"driver": check_driver, "system": check_system, "theme": check_theme}


def validate(meta, entries):
    errors = []
    check_common(meta, errors)
    check = CHECKS.get(package_type(meta))
    if check:
        check(meta, entries, errors)
    return errors


def install_target(meta):
    kind = package_type(meta)
    name = meta["name"]
    targets = {
        "app": "/apps/%s.osp" % name,
        "driver": "/lib/drivers/%s" % name,
        "system": "/system/overlay",
        "theme": "/etc/themes/%s" % name,
    }
    return targets[kind]
