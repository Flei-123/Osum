# tools/devmodel

Gate for the kernel device model (`kernel/devmodel`, `kernel/drv/evdev`).

- `run.sh` -- entry point: `/root/jarvis/bin/heavy bash tools/devmodel/run.sh [KERNEL_IMG]`
- `t_devices.c` -- guest program using the host's glibc `libudev.so.1` and `libSDL2`
- `required.txt` -- checks that must PASS
