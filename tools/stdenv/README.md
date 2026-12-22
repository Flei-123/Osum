# tools/stdenv

Gate for the standard process environment: the POSIX `PATH` search of the
shell and helpers, per-process environment inheritance, long and many shell
variables, `/usr/bin/env` shebang scripts and `~/.profile`.

Entry point: `run.sh` (needs QEMU). It also fails the build when a command
starter prefixes `/bin/` by hand again or the global environment syscall
returns. The counter-proof rebuilds the shell with the old `/bin/`-only lookup.
