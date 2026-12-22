# SPDX-License-Identifier: GPL-2.0-only
"""gcc's own programs (cc1, cc1plus, lto1, lto-dump), rebuilt as position independent executables.

Debian links them at a fixed address and they are ~40 MB. The kernel places fixed address programs in a low
window that ends at 16 MiB on the product kernel (tools/lib/kernelbase.sh), so they cannot load. Remove this
module once the kernel loads large fixed address programs.
"""
import os
import shutil
import subprocess
import tempfile

import fetch

VERSION = "14.2.0"
TARBALL = "gcc-%s.tar.xz" % VERSION
URL = "https://ftp.gnu.org/gnu/gcc/gcc-%s/%s" % (VERSION, TARBALL)
SHA256 = "a7b39bc69cbf9e25826c5a60ab26477001f7c08d85cec04bc0e29cabed6f3cc9"
TRIPLE = "x86_64-linux-gnu"
LIBEXEC = "usr/libexec/gcc/%s/14" % TRIPLE
# Built file in the gcc object directory -> where Debian keeps it in the package.
PROGRAMS = {
    "cc1": LIBEXEC + "/cc1",
    "cc1plus": LIBEXEC + "/cc1plus",
    "lto1": LIBEXEC + "/lto1",
    "lto-dump": "usr/bin/%s-lto-dump-14" % TRIPLE,
}
# The layout Debian configures, so its driver, headers and libraries fit the rebuilt programs.
CONFIGURE = (
    "--prefix=/usr", "--libdir=/usr/lib", "--libexecdir=/usr/libexec",
    "--build=" + TRIPLE, "--host=" + TRIPLE, "--target=" + TRIPLE,
    "--with-gcc-major-version-only", "--program-suffix=-14", "--enable-multiarch", "--disable-multilib",
    "--enable-languages=c,c++,lto", "--enable-host-pie", "--enable-default-pie", "--enable-cet",
    "--enable-linker-build-id", "--enable-threads=posix", "--enable-clocale=gnu", "--enable-gnu-unique-object",
    "--with-tune=generic", "--without-zstd", "--disable-bootstrap", "--disable-nls",
)
MAX_JOBS = 16


def _run(command, cwd):
    with open(os.path.join(cwd, "hostpie.log"), "ab") as log:
        done = subprocess.run(command, cwd=cwd, stdout=log, stderr=log)
    if done.returncode:
        with open(os.path.join(cwd, "hostpie.log"), "rb") as log:
            tail = log.read()[-3000:].decode("utf-8", "replace")
        raise SystemExit("devpkgs: %s failed:\n%s" % (command[0], tail))


def _source_tarball(cache):
    os.makedirs(cache, exist_ok=True)
    path = os.path.join(cache, TARBALL)
    if not os.path.exists(path):
        fetch.download(URL, path)
    actual = fetch.sha256_file(path)
    if actual != SHA256:
        os.unlink(path)
        raise SystemExit("devpkgs: %s: sha256 %s is not the pinned one" % (TARBALL, actual))
    return path


def _build(cache, out):
    tarball = _source_tarball(cache)
    with tempfile.TemporaryDirectory(prefix="hostpie.") as work:
        _run(["tar", "-xf", os.path.abspath(tarball)], work)
        source = os.path.join(work, "gcc-" + VERSION)
        # gmp, mpfr, mpc and isl are linked in statically; the script checks their sha512 sums.
        _run(["./contrib/download_prerequisites"], source)
        objects = os.path.join(work, "obj")
        os.makedirs(objects)
        _run([os.path.join(source, "configure"), *CONFIGURE], objects)
        jobs = min(os.cpu_count() or 1, MAX_JOBS)
        _run(["make", "-j%d" % jobs, "CFLAGS=-O2", "CXXFLAGS=-O2", "all-gcc"], objects)
        staged = out + ".part"
        shutil.rmtree(staged, ignore_errors=True)
        os.makedirs(staged)
        for name in PROGRAMS:
            shutil.copy2(os.path.join(objects, "gcc", name), os.path.join(staged, name))
            subprocess.run(["strip", os.path.join(staged, name)], check=True)
        os.rename(staged, out)


def install(stage, cache, gcc_version):
    """Replaces Debian's programs in `stage` with the position independent builds."""
    if not gcc_version.startswith(VERSION + "-"):
        raise SystemExit("devpkgs: hostpie builds gcc %s, the lock file has %s" % (VERSION, gcc_version))
    built = os.path.join(cache, "hostpie-" + VERSION)
    if not os.path.isdir(built):
        _build(cache, built)
    for name, rel in PROGRAMS.items():
        target = os.path.join(stage, rel)
        if not os.path.isfile(target):
            raise SystemExit("devpkgs: gcc package no longer ships " + rel)
        shutil.copy2(os.path.join(built, name), target)
