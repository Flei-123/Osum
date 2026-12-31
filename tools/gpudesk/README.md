# gpudesk

The desktop compositor on the graphics card (roadmap r5, `docs/GPU-PLAN.md` 17.5). Hand-started as root on a machine
with the i915 module; not part of any image yet.

| File | Job |
|---|---|
| `scene.fi`, `rect.fi` | window table of the kernel -> ordered layers and damage |
| `compose.comp` (`compose.spv`) | the compute shader: backdrop, picture, shadow |
| `pipeline.fi`, `render.fi` | Vulkan pipeline; one frame into an off-screen buffer, then into the scan-out |
| `drm_scanout.fi`, `shmimport.fi`, `pictures.fi` | scan-out and window pictures as dma-buf, no CPU copy |
| `wmclient.fi` | `WM_COMP`, window table, `WM_BUFFD` |
| `gpudesk.fi` | the program |
| `coherency.fi` | device check: does the GPU read what the CPU wrote? |
| `oracle.fi` | host test of scene + render + shader |

Gate: `run.sh` (host Vulkan driver, with counter-proofs). The fallback after death or hang of an owning compositor is
`tools/comp/present.sh` 4b/4c. Device builds: `build.sh`.

After editing the shader: `glslangValidator -V --target-env vulkan1.0 compose.comp -o compose.spv`.

Not drawn yet: title bars and frames of decorated windows, glass / blur, the theme's corner radius.
