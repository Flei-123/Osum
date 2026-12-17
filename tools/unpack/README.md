# tools/unpack

Gate for `lib/unpack` (.deb and squashfs readers). `probe.fi` is a small host/guest program that lists, reads and
extracts; `run.sh` compares it with the real tools (dpkg-deb, unsquashfs) on generated fixtures and, with
`UNPACK_REAL_DEB=<file.deb>`, on a real Debian package; `mkfixtures.py` builds the fixture tree, the hostile deb and
the byte-level mutants (flip, cut, poke, junk prefix). The same `probe.fi` is built for the OrientOS guest
(`--profile=app`) as `tools/foreignapps/qemu` uses it to unpack a deb on the device.

Run: `bash tools/unpack/run.sh` (about 1 min, no root, no network).
