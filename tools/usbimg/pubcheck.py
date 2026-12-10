#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""tools/usbimg/pubcheck.py -- ROUND LIVE: is this root image fit to publish?

    pubcheck.py [--universal] <root.img | usb.img>

Reads the OFS root back with tools/osum/mkfs.py (the host's second
implementation of the format) and fails unless

  * /etc/passwd, /etc/shadow, /etc/group name exactly root (live system, no account),
  * root has no password hash in /etc/shadow (empty or locked),
  * /users/ holds nothing but root/,
  * /etc/autologin names root,
  * no /etc/wlan.conf (Wi-Fi secrets),
  * no path carries a bridge, package or debug name (FORBIDDEN_NAME_PARTS),
  * the name "tester" appears in none of those files.

Given a whole USB image (.img) it takes the root from partition 2
(the one the stick actually boots) and checks that one.
--universal checks the delivery stick: the jarvisd package and its enrollment
token are expected (no pre-paired device.key), every other check stays.
Exit 0 = fit, 1 = not fit (every reason is printed).
"""
import os, subprocess, sys, tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', 'osum'))
import mkfs  # noqa: E402
sys.path.insert(0, HERE)
import stickroot  # noqa: E402

LIVE_ACCOUNT = 'root'
FORBIDDEN_NAME_PARTS = ('jarvis', 'jmlink', 'odb', 'dbgsrv', 'xremote', 'freeviewer', 'snip')


UNIVERSAL_ALLOWED_PARTS = ('jarvis',)
DEVICE_KEY = '/etc/jarvis/device.key'
ENROLL_TOKEN = '/etc/jarvis/enroll.token'


def forbidden_names(paths, universal=False):
    parts = [p for p in FORBIDDEN_NAME_PARTS if not (universal and p in UNIVERSAL_ALLOWED_PARTS)]
    return ['file name %s carries %r' % (p, part)
            for p in sorted(paths) for part in parts if part in p.lower()]


def universal_findings(paths):
    bad = ['%s is in the universal image' % DEVICE_KEY] if DEVICE_KEY in paths else []
    if ENROLL_TOKEN not in paths:
        bad.append('%s is missing in the universal image' % ENROLL_TOKEN)
    return bad


def root_from_usb(path, work):
    return stickroot.extract(path, os.path.join(work, 'root.img'))


def devparts(kind):
    out = []
    with open(os.path.join(HERE, 'devparts.conf')) as handle:
        for line in handle:
            key, _, value = line.rstrip('\n').partition(' ')
            if key == kind and value:
                out.append(value)
    return out


def listed_paths(img):
    lst = subprocess.run([sys.executable, os.path.join(HERE, '..', 'osum', 'mkfs.py'),
                          'list', img], capture_output=True, text=True).stdout
    return {l.split()[0] for l in lst.splitlines() if l.strip()}


def menu_from_usb(path, work):
    out = os.path.join(work, 'osboot.cfg')
    subprocess.run(['mcopy', '-o', '-i', '%s@@1M' % path, '::/osboot.cfg', out],
                   capture_output=True)
    if not os.path.exists(out):
        return None
    with open(out) as handle:
        return handle.read()


def dev_findings(paths, menu):
    bad = ['dev file %s is in the image' % f for f in devparts('file') if f in paths]
    if menu is None:
        return bad
    for line in menu.splitlines():
        stripped = line.strip()
        if stripped.startswith('entry '):
            bad.extend('dev boot entry %r' % stripped for p in devparts('entry') if p in stripped)
        if stripped.startswith('cmdline '):
            words = set(stripped[len('cmdline '):].split())
            bad.extend('dev boot word %r' % w for w in devparts('word') if w in words)
    return bad


def read(fs, p):
    try:
        ino = fs.resolve(p)
    except Exception:
        return None
    if ino in (None, 0):
        return None
    try:
        return fs.read_at(ino, 0, fs.iget(ino, mkfs.I_SIZE)).decode('utf-8', 'replace')
    except Exception:
        return None


def user_homes(fs, img):
    try:
        return sorted(n for n in fs.dir_names('/users') if n not in ('.', '..'))
    except AttributeError:
        lst = subprocess.run([sys.executable, os.path.join(HERE, '..', 'osum', 'mkfs.py'),
                              'list', img], capture_output=True, text=True).stdout
        return sorted({l.split()[0].split('/')[2] for l in lst.splitlines()
                       if l.startswith('/users/') and len(l.split()[0].split('/')) > 2
                       and l.split()[0].split('/')[2]})


def account_findings(fs, img):
    bad = []
    for f in ('/etc/passwd', '/etc/shadow', '/etc/group'):
        t = read(fs, f)
        if t is None:
            bad.append('%s missing' % f)
            continue
        names = {l.split(':')[0] for l in t.splitlines() if l.strip()}
        if names != {LIVE_ACCOUNT}:
            bad.append('%s names %s, allowed %s' % (f, sorted(names), [LIVE_ACCOUNT]))
        if 'tester' in t.lower():
            bad.append('%s mentions tester' % f)
    for l in (read(fs, '/etc/shadow') or '').splitlines():
        parts = l.split(':')
        if parts[0] == LIVE_ACCOUNT and (len(parts) < 2 or parts[1] not in ('', '!', '*')):
            bad.append('root carries a password hash in /etc/shadow')
    homes = user_homes(fs, img)
    if not set(homes) <= {LIVE_ACCOUNT}:
        bad.append('/users/ holds %s' % homes)
    al = (read(fs, '/etc/autologin') or '').split()
    if al[:1] != [LIVE_ACCOUNT]:
        bad.append('/etc/autologin says %r, want %r' % (al[:1], LIVE_ACCOUNT))
    return bad


def main(argv):
    if len(argv) < 2 or (argv[1] == '--universal' and len(argv) < 3):
        print(__doc__)
        return 2
    universal = argv[1] == '--universal'
    img = argv[-1]
    with tempfile.TemporaryDirectory() as work:
        menu = None
        if open(img, 'rb').read(4096)[510:512] == b'\x55\xaa':
            menu = menu_from_usb(img, work)
            img = root_from_usb(img, work)
        fs = mkfs.load(img)
        bad = account_findings(fs, img)
        if read(fs, '/etc/wlan.conf') is not None:
            bad.append('/etc/wlan.conf is in the public image')
        paths = listed_paths(img)
        bad.extend(forbidden_names(paths, universal))
        if universal:
            bad.extend(universal_findings(paths))
        bad.extend(dev_findings(paths, menu))
        for b in bad:
            print('pubcheck: NOT FIT --', b)
        if not bad:
            print('pubcheck: fit -- root only, no bridge, package or debug files')
        return 1 if bad else 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
