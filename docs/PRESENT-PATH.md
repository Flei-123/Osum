# From window to screen (r13, r14)

## The path of one picture
1. A client draws into its window buffer (shared memory) and reports damage.
2. The window server composes the damaged rectangles into the back surface in RAM (`wmcompose.compose_frame`, lock
   `S_CLOCK`). Half-drawn composition is never visible: the screen is not this buffer.
3. The picture reaches the screen by exactly one of:

| Display | Step to the screen | Tear-free? |
|---|---|---|
| VBE (QEMU std VGA, word `flip`) | full copy into the hidden page, `VBE_Y_OFFSET` flip | yes (word `vsync`) |
| Intel native (`igback`), `ramback` test double | full copy into the hidden buffer, plane flip | yes |
| Intel display, copy path (firmware framebuffer, `lkpi-i915`) | damaged rectangles copied into the scanned-out buffer, placed by `beam.wait` | yes while the copy is shorter than a frame |
| AMD / no Intel raster register, `lkpi-amdgpu`, GOP only | plain copy into the scanned-out buffer | no |
| virtio-gpu, vmsvga | transfer command, the host shows it | host decides |

## Where unfinished pictures could be seen
- Copy path, large rectangle (full screen, big window moved or resized): the old beam rule asked the copy to end before the
  raster came back to the first row, which no full-screen copy can, so it was copied at once and tore.
  `kernel/drv/gpu/beamrule.fi` only asks the top-down copy to stay ahead of the raster.
- Window resize, maximise, leaving a tab group: the window pointed at its new buffer before it held a picture
  (`kernel/ui/wm/wmkeep.fi`, gate `winhalf`).
- Concurrent presenters: covered by `S_CLOCK` (gate `presrace`).

## Not covered: page flip behind a Linux KMS driver
`k_panel_attach` hands the kernel one buffer, so `lkpi-i915` / `lkpi-amdgpu` cannot flip. A common solution needs a second
buffer (or a double-height one) and a module hook that only writes registers, like `place_cursor`: the module has one flow
of control under the file system lock, so the compositor must not start a blocking atomic commit. The kernel side already
exists (`fb.ext_attach`). Without it AMD stays on the plain copy.
