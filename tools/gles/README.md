# tools/gles

Generators and the gate of `lib/gles` and `lib/egl`.

- `genenums.py ROOT [INCLUDE]`: numbers of OpenGL and EGL from the headers of Khronos -> `lib/gles/gl.fi`, `lib/egl/number.fi`.
- `gencalls.py ROOT [INCLUDE]`: exported functions -> `lib/gles/calls.fi`, `lib/egl/find.fi`. Exit 1 when a function of `gl3.h` is missing.
- `aliases.txt`: names of extensions for functions that exist without the ending as well.
- `run.sh`: gate `gles`. `functional.txt`, `khronos.txt`: the groups it takes cases from, dEQP and the suite of Khronos; `not-offered.txt`: why a case may be missing.
- `hw.sh DEVICE [EVERY]`: the same cases on the GPU of a device (those of `khronos.txt` with `CASES`), `hwround.sh` is its part over there. `hw-known.txt`: cases Mesa fails on the same GPU, too. By hand, before OpenGL or the draws of `lib/gpu` change on a device.
- `tests/`: programs for what no suite covers: images (`images.c`), OpenGL without ES (`opengl.c`), dma-bufs and sync files (`buffers.c`), libgbm (`gbm.c`), windows (`windows.c`).
- `windows.sh FOLDER`: `windows.c` on a desktop nobody sees, without a GPU. Part of the gate.
- `hwtests.sh DEVICE`: all of `tests/` on the GPU of a device, with our library and with Mesa. DEVICE is the id of the bridge (`osum-...`).
