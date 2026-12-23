# tools/linuxdev

Everyday development in the guest with real tools on four processors: python `multiprocessing` (musl python of
an Alpine root and the glibc python of the host), `make -j4` with both jobserver styles, cmake/ninja and long
command lines.

- `run.sh <workdir>`: the gate. `<workdir>` is an Alpine root made by `tools/linuxapps/prep-apps.sh` with
  `python3 make tcc tcc-dev musl-dev cmake ninja`. Boots it through `tools/linuxapps/run.sh`.
- `guest.sh`: the checks, run by the guest's busybox.
- `mp_check.py`: what `multiprocessing` needs (semaphores, shared memory, fd passing).
- `required.txt`: the checks that must pass.

Related: `tools/unterbau/t_execbig.c` (argument limits) and `t_semopen.c` (`/dev/shm` semantics).
