# gpudesk

The desktop compositor on the graphics card (roadmap r5, `docs/GPU-PLAN.md` 17.5). Hand-started as root on a machine
with the i915 module; not part of any image yet.

| File | Job |
|---|---|
| `scene.fi`, `rect.fi` | window table of the kernel -> ordered layers and damage |
| `compose.comp` (`compose.spv`) | the compute shader: backdrop, picture, shadow |
| `pipeline.fi`, `pass.fi`, `render.fi` | Vulkan pipeline and dispatch; one frame into an off-screen buffer, then into the scan-out |
| `glass.fi`, `blurpass.fi` | blur and taskbar glass on the GPU, the integer maths of `wmd_blurmath` |
| `winglass.fi` | backdrop of glass windows (`WS_GLASS`), computed on the CPU with the kernel's `lib/fui/frost` |
| `pointer.fi` | software pointer, shape from `lib/cursor` |
| `drm_scanout.fi`, `shmimport.fi`, `pictures.fi` | scan-out and window pictures as dma-buf, no CPU copy |
| `wmclient.fi` | `WM_COMP`, window table, `WM_BUFFD` |
| `decor.fi` | frames, title bars and caption buttons, painted by `kernel/user/wmd` (`wmd_chwin`) into one picture per window |
| `takeover.fi` | attach again after the lock screen / magnifier; give up after three short runs |
| `stage.sh` | builds need the sources on top of `kernel/user` (shared painters) |
| `gpudesk.fi` | the program |
| `coherency.fi` | device check: does the GPU read what the CPU wrote? |
| `oracle.fi`, `oracle_chrome.fi`, `oracle_glass.fi`, `oracle_rig.fi` | host tests of scene, decoration, render, shader, take-over |
| `perf.sh` | QEMU run of the measuring program `deskperf` |

Gate: `run.sh` (host Vulkan driver, with counter-proofs). The fallback after death or hang of an owning compositor is
`tools/comp/present.sh` 4b/4c. Device builds: `build.sh`.

After editing the shader: `glslangValidator -V --target-env vulkan1.0 compose.comp -o compose.spv`.

Not drawn yet: window animations, paned surfaces of a glass client (`wmpanes`), the tiling bars.

Not yet proven: equality with a real kernel screenshot. `wmd dump=K` writes the input of a judged cycle and the screen
to the console; the host replay that reads it is not written.

Measuring on a device: `deskperf seconds=30` (`kernel/user/deskperf.fi`), once without and once with `gpudesk`.
