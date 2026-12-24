#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""mkroot.py -- turn a directory root filesystem (e.g. an Alpine root with `apk add firefox`) into a mkfs.py spec.

    python3 -I mkroot.py <rootdir> <spec-out> [--files list.txt]... [--tree /usr/lib/firefox]... [--base]
                         [--skip /usr/lib/firefox/libgkcodecs.so]... [--probe /etc/probe.sh=host.sh]...

  --base   take /bin /sbin /etc /usr/bin /usr/sbin /lib (without /lib/apk) completely, plus the base directories
  --files  a list of absolute guest paths (e.g. from `straceset.py --files`); each existing path is taken with its
           symlink chain (link kept as `path->target`, the real file is taken too)
  --tree   take a whole directory tree
  --libs-of  take a shared library and everything it needs (DT_NEEDED closure, searched in its RUNPATH, /usr/lib and /lib)
  --skip   leave this path out
Output: one spec per line, parents first: `/dir/@755`, `/f=<host>@mode`, `/l->target`. Hostile paths are not followed
outside <rootdir>. Prints a size summary.
"""
import os
import subprocess
import sys

LIB_DIRS = ('/usr/lib', '/lib')


def dynamic_deps(path):
    """-> (needed sonames, RUNPATH directories) of an ELF file"""
    out = subprocess.run(['readelf', '-d', path], capture_output=True, text=True, check=False).stdout
    names, runpath = [], []
    for line in out.splitlines():
        if '[' not in line:
            continue
        value = line.split('[', 1)[1].split(']', 1)[0]
        if '(NEEDED)' in line:
            names.append(value)
        elif '(RUNPATH)' in line or '(RPATH)' in line:
            runpath += [d for d in value.split(':') if d.startswith('/')]
    return names, runpath


def main(argv):
    if len(argv) < 2:
        print(__doc__)
        return 2
    root = os.path.realpath(argv[0])
    out = argv[1]
    lists, trees, skips, extra, libs_of = [], [], set(), [], []
    base = False
    i = 2
    while i < len(argv):
        a = argv[i]
        if a == '--files':
            lists.append(argv[i + 1]); i += 2
        elif a == '--tree':
            trees.append(argv[i + 1]); i += 2
        elif a == '--libs-of':
            libs_of.append(argv[i + 1]); i += 2
        elif a == '--skip':
            skips.add(os.path.normpath(argv[i + 1])); i += 2
        elif a == '--probe':
            extra.append(argv[i + 1]); i += 2
        elif a == '--base':
            base = True; i += 1
        else:
            i += 1
    want = {}

    def host(p):
        return os.path.join(root, p.lstrip('/'))

    def add(p, depth=0):
        p = os.path.normpath(p)
        if p == '/' or p in want or any(p == k or p.startswith(k + '/') for k in skips) or depth > 12 or '=' in p:
            return
        h = host(p)
        if not os.path.lexists(h):
            return
        par = os.path.dirname(p)
        par_host = os.path.normpath(host(par))
        real = os.path.realpath(par_host)
        if real != par_host:
            if real.startswith(root + '/'):
                add(os.path.join(real[len(root):], os.path.basename(p)), depth + 1)
            return
        if par != '/':
            add(par, depth + 1)
        if os.path.islink(h):
            t = os.readlink(h)
            want[p] = ('l', t)
            tp = t if t.startswith('/') else os.path.join(os.path.dirname(p), t)
            add(tp, depth + 1)
        elif os.path.isdir(h):
            want[p] = ('d', None)
        elif os.path.isfile(h):
            want[p] = ('f', h)

    def add_with_needed(p, seen):
        # Libraries a program only dlopen()s (Firefox -> libavcodec for H.264) never show up in an strace of
        # `--version`; take them with their whole DT_NEEDED closure instead.
        add(p)
        h = os.path.realpath(host(p))
        if h in seen or not os.path.isfile(h):
            return
        seen.add(h)
        names, runpath = dynamic_deps(h)
        for soname in names:
            for d in (*runpath, *LIB_DIRS):
                if os.path.lexists(host(d + '/' + soname)):
                    add_with_needed(d + '/' + soname, seen)
                    break

    def add_tree(p):
        add(p)
        h = host(p)
        if os.path.isdir(h) and not os.path.islink(h):
            for dp, dn, fn in os.walk(h):
                rel = '/' + os.path.relpath(dp, root)
                for n in sorted(dn) + sorted(fn):
                    add(os.path.join(rel, n))

    if base:
        for d in ('/bin', '/sbin', '/etc', '/usr/bin', '/usr/sbin', '/lib', '/root', '/var', '/tmp', '/proc', '/sys', '/run', '/dev', '/w', '/usr/lib', '/usr/share'):
            add(d)
        for d in ('/bin', '/sbin', '/etc', '/usr/bin', '/usr/sbin'):
            add_tree(d)
        for n in sorted(os.listdir(host('/lib'))):
            if n != 'apk':
                add_tree('/lib/' + n)
    for t in trees:
        add_tree(t)
    needed_seen = set()
    for lib in libs_of:
        add_with_needed(lib, needed_seen)
    for lf in lists:
        for l in open(lf, errors='replace'):
            l = l.strip()
            if l.startswith('/') and not l.startswith(('/proc', '/dev', '/sys')):
                add(l)
    dirs = sorted(p for p, (k, _) in want.items() if k == 'd')
    for d in ('/proc', '/dev', '/sys', '/run', '/tmp', '/w', '/var/log', '/root'):
        if d not in want:
            dirs.append(d)
    dirs = sorted(set(dirs), key=lambda p: (p.count('/'), p))
    total = 0
    nfile = nlink = 0
    with open(out, 'w') as f:
        for d in dirs:
            f.write(d.rstrip('/') + '/@755\n')
        for p in sorted(want):
            k, v = want[p]
            if k == 'f':
                st = os.stat(v)
                mode = st.st_mode & 0o777
                f.write('%s=%s@%o\n' % (p, v, mode if mode else 0o644))
                total += st.st_size
                nfile += 1
            elif k == 'l':
                f.write('%s->%s\n' % (p, v))
                nlink += 1
        for e in extra:
            g, h = e.split('=', 1)
            f.write('%s=%s@755\n' % (g, h))
    print('mkroot: %d dirs, %d files (%.1f MiB), %d symlinks -> %s' % (len(dirs), nfile, total / 1048576.0, nlink, out))
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
