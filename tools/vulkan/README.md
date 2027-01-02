# tools/vulkan

Tests and measurements of the Vulkan driver in `lib/vulkan`.

On the host:

- `run.sh` (gate `vulkan`): every picture of `draw.c` and its headers against lavapipe, then mutants of the library, each of which must
  change a picture. A new header is included in `draw.c`; `run.sh` finds its pictures by itself.
- `cts.sh` (gate `vulkancts`): the cases in `cts-passing.txt` must keep passing. `cts.py LIBRARY CASES RESULTS` tries others.
- `bench.sh`: speed of the CPU renderer.
- `genproc.py`: writes `vkproc.fi` and `vkextlist.fi` from the exports and `extensions.txt`; run it after adding a function.

On a device over the bridge (`hw.sh` is what they share, with a lock that lets only one run at a time use a device; nothing is installed there):

- `hwdraw.sh DEVICE`: the same pictures, drawn by the GPU.
- `hwbench.sh DEVICE`: frame times of Vulkan against Mesa.
- `hwgl.sh DEVICE [SCENE]`: frame times of OpenGL (`gl/`) on `lib/gles` and through Zink on our driver against Mesa's own OpenGL, and a comparison of the pictures.
