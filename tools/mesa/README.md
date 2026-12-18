# tools/mesa

Mesa 26.1.6 builds for the guest (Alpine/musl root, `bwrap`) and the gates around them.

| File | Purpose |
|---|---|
| `build.sh`, `build-inner.sh` | virgl + softpipe package (`mesa-virgl`), `MESA_INNER` swaps the inner script, `MESA_REPORT` keeps its report instead of packaging |
| `build-intel-inner.sh`, `intelprobe.sh`, `uapicheck.py` | gate `mesaintel`: iris + anv compile and link (no install, nothing runs); every i915 ioctl they issue exists in the pinned 6.12.101 uAPI header (the kernel side is i915 on linuxkpi, `docs/GPU-PLAN.md` ladder M3) |
| `probe.sh`, `fxgpu.sh`, `egl.sh`, `deqp*.sh` | QEMU/virgl gates (render node, EGL, Firefox WebRender, dEQP) |

Callers: `intelprobe.sh` via `heavy` (needs network for `apk`). Related gates: `lkpidrm`, `drmlib`, `gcbridge`.
