# tools/devpkgs

Developer packages for the store: `dev-base`, `dev-git`, `dev-python`,
`dev-c`, `dev-node` and the collection `dev-all`. Debian 13 (glibc) binaries on
top of `runtime-glibc-debian13`, unpacked to the usual `/usr` paths.

- `seeds.tsv`: which Debian packages each developer package starts from.
- `devpkgs.lock`: pinned `.deb` files with SHA-256.
- `mkdevpkgs.py lock`: re-resolves the closure and rewrites the lock.
- `mkdevpkgs.py build --out <dir> --launcher <lxapp.elf> [--key <k>]`: builds the `.opk` files and parts.
- `hostpie.py`: rebuilds cc1, cc1plus, lto1 and lto-dump as PIE (Debian links them at a fixed
  address above the 16 MiB the kernel allows). The first build takes minutes and is cached.
- `run.sh` + `gate/`: installs through the real store path in QEMU and runs the
  developer chain (clone, make, venv, pip, shebang, npm, push).

Publishing: `tools/linuxapps/lxstore/stage_feed.sh <out-dir> --live`.

Removing `dev-all` removes only the collection entry, not the other packages.
