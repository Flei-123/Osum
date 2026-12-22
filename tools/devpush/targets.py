"""Which files on a device hold one program, and what restarting it means."""

import glob
import os

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

# A broken binary here costs the device itself (the bridge, pid 1) or needs a setuid bit this path does not set.
PROTECTED = ("jarvisd", "jarvisctl", "init", "install", "installer", "su", "passwd")

# program -> process name of the instances the kernel starts again on its own (kernel/ui/kgui `shell_respawn`)
SUPERVISED = {"taskbar": "taskbar", "launcher": "starter"}


def bundle_paths(program, root=ROOT):
    """The `/apps/<app>.osp/start` copies of a program, from the bundles in assets/apps."""
    paths = []
    for start in sorted(glob.glob(os.path.join(root, "assets", "apps", "*.osp", "start.txt"))):
        with open(start, encoding="ascii") as handle:
            lines = [line.strip() for line in handle if line.strip() and not line.startswith("#")]
        if lines and lines[0] == "/bin/" + program:
            paths.append("/apps/%s/start" % os.path.basename(os.path.dirname(start)))
    return paths


def candidates(program, root=ROOT):
    return ["/bin/" + program] + bundle_paths(program, root)
