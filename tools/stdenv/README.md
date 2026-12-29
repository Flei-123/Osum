# tools/stdenv

Gate for the standard process environment: the POSIX `PATH` search of the
shell and helpers, per-process environment inheritance, long and many shell
variables, `/usr/bin/env` shebang scripts, `~/.profile`, and that a long
script runs completely or is refused, never cut off.

Entry point: `run.sh` (needs QEMU). It also fails the build when a command
starter prefixes `/bin/` by hand again or the global environment syscall
returns. The counter-proof rebuilds the shell with the old `/bin/`-only lookup.

`/usr/bin/env` on a real system is made by `init` at every boot
(`kernel/user/basealias.fi`, checked by gate `init`); the image builder and the
OTA overlay must not add it, and the ratchet here keeps it that way.
