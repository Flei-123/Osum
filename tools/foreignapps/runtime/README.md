# tools/foreignapps/runtime

Builds `runtime-glibc-debian13`, the shared glibc runtime that converted .deb/AppImage apps name with
`deps=` (opk) and `needs=` (lx.app, staged by `stored`, checked by `lxapp start`).

- `seeds.tsv`: seed packages and excluded packages (maintainer-script machinery); `debindex.py`: closure over the
  trixie `Packages` index; `mkruntime.py lock` writes `runtime-glibc-debian13.lock` (name, version, pool file, SHA-256).
- `mkruntime.py build --out DIR --launcher FILE [--key KEY]`: downloads the locked .debs (hash must match), unpacks them
  (`stage.py`: usr-merge paths under `usr/`, docs/locales pruned, real loader file at `/lib64/ld-linux-x86-64.so.2`),
  generates glib schemas and the MIME cache (`post.py`), and builds the opk plus payload parts with `mkpkgs`.
- `etc/`: configuration this repository adds (the system bus of `kernel/user/xdgsession.fi`).
- Layout in the guest: `/usr/lib/x86_64-linux-gnu` (libs), `/lib64` (loader), `/lib/x86_64-linux-gnu` (link to the libs,
  for linker scripts that name the old directory), `/etc/fonts`, `/usr/share/{fonts,glib-2.0,mime,icons}`.
- `tree.py OUT --seeds FILE`: the locked runtime plus the Debian packages of FILE as a guest tree (gates
  `tools/minecraft`, `tools/pulse`).
- Sound: `libpulse0` and the `alsa-pulse` plugin are part of the runtime and ALSA's default device is the server
  socket (`post.py`), so every glibc app plays through `/bin/pulsed`.
- Test: `python3 -I tools/foreignapps/runtime/test_runtime.py`; the full flow runs in `tools/foreignapps/qemu/gate.sh`.
