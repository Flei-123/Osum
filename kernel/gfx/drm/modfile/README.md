# kernel/gfx/drm/modfile

`/dev/dri` served by a Linux render driver module (linuxkpi). When a module registers (`k_drm_files_register`), every
`open` of card0/renderD128 gets a file of that module instead of a client of the core, and `ioctl`, `mmap`, `read`,
`poll` and `close` go to it. A driver that is a backend of the generic GPU core (`gpucore/gcbridge.fi`) cannot register:
there the core's own ioctls own the nodes. KMS-only drivers (bochs) never register; they stay a display backend.

- `modbackend.fi`: the one registered C entry and the call into it (binds the driver context; callers hold the fs lock).
- `modfd.fi`: module files (card, render, dma-buf, syncobj, sync file) as `K_DRM` open files with ids from `drmgone.MOD_BASE`.
- `modio.fi`: the entry points the core uses (`drmclient`, `drmioctl`, `drmread`, `drmmap`).
- `modmap.fi`: module pages in user mappings (a list of frames, cached or write-combined); the module frees them only after the last mapping is gone.
- `moduser.fi`: user memory and descriptors of the calling process, as the module sees them.
- `modload.fi`: engine busy times of the module's GPU for `/proc/gpu` (task manager).
- `modtick.fi`: the task that calls the module when nobody else does (10 ms after use, up to 1 s when idle), so its timers, work and
  polled interrupts run and the GPU can go to sleep.
- `modksym.fi`: the C entry points (`k_drm_*`).

Module side: `compat/linuxkpi/shim/drmrt/{file_ops,user_call,map_capture}.c`. Gate: `drmfiles` (`tools/drm/drmfiles.sh`).
