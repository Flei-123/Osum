# tools/vscodium

Proves that VSCodium (Electron) works as a code editor for a normal user on OrientOS. Gate `vscodium` (nightly).

- `prep.sh <workdir>` builds the guest root once: Alpine (busybox, bash, git), the glibc runtime of
  `tools/foreignapps/runtime` and the VSCodium `.deb` pinned by `codium.sha256`.
- `run.sh <workdir>` boots it (through `tools/linuxapps/run.sh`) as uid 1000: node-pty with an interactive bash,
  shell-environment resolution, window with an open folder, edit + save typed with `../linuxapps/sendkeys.py`.
- `guest/` is what runs inside the guest.

## Sandbox (open)

The gate and the manual probes start VSCodium with `--no-sandbox`. Without it Chromium aborts: its setuid helper
`chrome-sandbox` needs `/proc/<pid>/fdinfo`, a root directory shared through `clone(CLONE_FS)` and `chroot` in that
helper; OrientOS has neither of the first two, and no PID/network/user namespaces. The foreign-app converter also
drops setuid bits on purpose (`tools/foreignapps/fa_safe.py`). No launcher shipped to users may add the flag without
that decision being made.
