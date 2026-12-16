import re
import sys

conf = open(sys.argv[1]).read()
build = open(sys.argv[2], encoding="latin-1").read()
allowed = re.findall(r"^command_allowed\s*=\s*(\S+)", conf, re.M)
reads = re.findall(r"^read\s*=\s*(\S+)", conf, re.M)
progs = set()
for line in build.splitlines():
    if "orientbus act settingsd" in line or "glogin lock login passwd su" in line:
        progs.update(re.findall(r"[a-z0-9]+", line))
for name in ("act", "svc"):
    if "/bin/" + name not in allowed:
        sys.exit("/bin/%s is not in command_allowed" % name)
    if name not in progs:
        sys.exit("%s is not in the stick PROGS list" % name)
for path in ("/etc/jarvismini.conf", "/etc/apprights.conf", "/etc/wmplug.conf", "/etc/hotkeys.conf"):
    if path not in reads and not ("--dev" in sys.argv and "/" in reads):
        sys.exit("%s is not readable" % path)
dev_check = "--dev" in sys.argv
for path in reads:
    if dev_check:
        break
    if path in ("/etc/shadow", "/etc/passwd", "/etc/", "/", "/etc/wlan.conf", "/etc/dbgsrv.token"):
        sys.exit("secret path readable: %s" % path)
subs = re.findall(r"^command_sub_allowed\s*=\s*(\S+)\s+(\S+)", conf, re.M)
for prog, sub in subs:
    if prog == "/bin/drvctl" and sub in ("remove", "ban", "aux"):
        sys.exit("drvctl %s must not be bridge-allowed" % sub)
for name in ("drvctl", "wlanctl"):
    if "/bin/" + name not in allowed:
        sys.exit("/bin/%s is not in command_allowed" % name)
    if not any(p == "/bin/" + name for p, _ in subs):
        sys.exit("/bin/%s has no command_sub_allowed rule (all subcommands would pass)" % name)
    if name not in build:
        sys.exit("%s is not built into the stick" % name)
for shell in ("/bin/sh", "/bin/busybox", "/bin/tar", "/bin/su", "/bin/wayd"):
    if shell in allowed and not dev_check:
        sys.exit("%s must not be bridge-allowed (free root execution)" % shell)
if "/bin/xfx" not in allowed:
    sys.exit("/bin/xfx is not in command_allowed")
if sorted(s for p, s in subs if p == "/bin/xfx") != ["install", "start", "status", "stop"]:
    sys.exit("/bin/xfx must allow exactly install, start, stop, status")
if re.search(r"^devmode\s*=\s*yes", conf, re.M) or re.search(r"^screenshot\s*=\s*always", conf, re.M):
    if "--dev" not in sys.argv:
        sys.exit("devmode / screenshot=always only belongs in permissions-hp-dev.conf")
print("ok")
