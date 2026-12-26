# tools/mesa/gputri

`t_gputri`, the M7 measurement program (`docs/GPU-PLAN.md` section 16): one triangle with OpenGL ES (GBM + EGL) and
with Vulkan, each rendered into a dma-buf, read back and compared at 100 points with a CPU reference (at most 2 per
channel). It prints the kernel driver and PCI id and refuses software renderers.

- Entry: `main.c`; `gl.c`, `vk.c` the two paths; `scene.c` triangle and reference; `device.c` device facts and
  dma-buf mapping. `build.sh` is called by `../build-inner.sh` (ships in the package) and by `test.sh`.
- Gates: `gputri` (`test.sh`, Vulkan path against host lavapipe with a fault-injection counter-proof),
  `gputrivirgl` (`virgl.sh`, OpenGL path from the package in QEMU, guest script `guest-virgl.sh`).
