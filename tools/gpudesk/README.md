# gpudesk

The desktop compositor on the graphics card (roadmap r5, `docs/GPU-PLAN.md` 17.5). In the image as `/bin/gpudesk`, started at sign-in only when
`/etc/gpudesk.on` exists (`kernel/user/gpusession.fi`), or by hand as root on a machine with the i915 module.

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
| `composer.fi` | one frame from a window table: buffers and step order, shared by gpudesk and the replay |
| `replay.sh`, `replay.fi`, `replay_dump.fi`, `replay_diff.py` | gate: `wmd dumpshown=N` in QEMU, composed again on the host, compared pixel for pixel |
| `autostart.sh` | gate: the sign-in switch, default off |
| `takeover.fi` | attach again after the lock screen / magnifier; give up after three short runs |
| `stage.sh` | builds need the sources on top of `kernel/user` (shared painters) |
| `gpudesk.fi` | the program |
| `coherency.fi` | device check: does the GPU read what the CPU wrote? |
| `importdiag.fi` | device check: names the step at which the scan-out or a window picture fails to import (an i915 module without the export ioctl answers -25) |
| `scancopy.fi` | device check: times 100 full-frame GPU copies into the scan-out |
| `oracle.fi`, `oracle_chrome.fi`, `oracle_glass.fi`, `oracle_rig.fi` | host tests of scene, decoration, render, shader, take-over |
| `perf.sh` | QEMU run of the measuring program `deskperf` |

Gate: `run.sh` (host Vulkan driver, with counter-proofs). The fallback after death or hang of an owning compositor is
`tools/comp/present.sh` 4b/4c. Device builds: `build.sh`.

After editing the shader: `glslangValidator -V --target-env vulkan1.0 compose.comp -o compose.spv`.

Not drawn yet: window animations, paned surfaces of a glass client (`wmpanes`), the tiling bars.

`replay.sh` proves equality with a real kernel screenshot for the standard desktop (file manager and start menu open).

Measuring on a device: `deskperf seconds=30` (`kernel/user/deskperf.fi`), once without and once with `gpudesk`.
