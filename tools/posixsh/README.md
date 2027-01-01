# tools/posixsh

Gates of the system shell (`kernel/user/sh.fi`, parts in `kernel/user/shell/`).

- `run.sh` (gate `posixsh`): host build with both compilers, every `cases/*.sh` must behave as under dash.
- QEMU half: `tools/posixshimage/` (gate `posixshimage`).
- `host/`: start code that lets the disk program run on the build host.
