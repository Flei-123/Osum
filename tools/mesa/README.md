# tools/mesa

Mesa 26.1.6 builds for the guest (Alpine/musl root, `bwrap`) and the gates around them.

| File | Purpose |
|---|---|
| `build.sh`, `build-inner.sh` | the package `mesa`: virgl, softpipe, iris, zink, anv, EGL/GBM, the Vulkan loader, `t_gputri`; no libLLVM (mesa-clc runs at build time only). `MESA_REPORT` also keeps the build report |
| `collect.py`, `mkpkg.py` | package tree (adds every NEEDED library linuxrt lacks) and store package |
| `gputri/` | M7 measurement program and its gates (`gputri`, `gputrivirgl`) |
| `gpuselect.sh` | gate: without i915 the launchers stay on software (`kernel/user/gpuenv.fi`) |
| `intelprobe.sh`, `uapicheck.py` | gate `mesaintel`: the package builds; every i915 ioctl Mesa issues exists in the pinned 6.12.101 uAPI header |
| `probe.sh`, `fxgpu.sh`, `egl.sh`, `deqp*.sh` | QEMU/virgl gates (render node, EGL, Firefox WebRender, dEQP) |

Which libc: Firefox and the Alpine apps are musl (this package); apps with `needs=runtime-glibc-debian13` use
Debian's Mesa 25.0.7 in that runtime (iris and zink included, no anv: `mesa-vulkan-drivers` is not seeded).

Callers: `build.sh` / `intelprobe.sh` via `heavy` (needs network for `apk`). Related gates: `lkpidrm`, `drmlib`,
`gcbridge`.

## Package, sign, install

```bash
heavy bash tools/mesa/build.sh <out>                                   # <out>/mesa-26.1.6
bash tools/sync/build.sh <bin> 0 lxapp
python3 -I tools/mesa/mkpkg.py <out>/mesa-26.1.6 --launcher <bin>/lxapp.elf --out <pkgs> --version 26.1.6
STAGE_OUT=<dir>/feed bash tools/linuxapps/lxstore/stage_feed.sh <pkgs>  # signed copy of the feed, live feed untouched
```

On a device without publishing (not tried on hardware), with `linuxrt` installed and the signed files copied over:

```
opk install mesa-26.opk
mkdir /usr/share/lx
cp mesa.tar.part* /usr/share/lx/
lxapp mesa install        # log: /var/log/lx-mesa.log
```

## Measuring on a device with i915 (not run on hardware)

M7 (triangle):

```
/usr/bin/t_gputri          # gl (iris) and vk (anv); exit 0 pass, 1 fail, 2 no device, 3 software renderer
```

Lines to read: `gputri.device` (kernel_driver=i915, pci id), `gl_renderer` / `vk_device`, `gl_samples` /
`vk_samples` (100/100), `*_dmabuf_mmap`. A GAP there means the desktop cannot map the buffer, so the launchers
stay on software (`drmnode.can_present`).

M8 (Firefox), with the two readout files of the `fxgpu` gate:

```
cp fxgpu-autoconfig.js /usr/lib/firefox/defaults/pref/autoconfig.js
cp fxgpu.cfg /usr/lib/firefox/fxgpu.cfg
xfx start                  # wait 40 s
cat /tmp/fxlm.txt          # FXHARDWARE yes|no, FXLM, FXDESC (GPU name), FXFEATURES
rm /usr/lib/firefox/defaults/pref/autoconfig.js /usr/lib/firefox/fxgpu.cfg
```

Proof that Firefox really draws on the GPU (its own report alone is not enough): while a page animates, take
`cat /proc/gpu` twice, about 30 s apart, and judge the two copies together with `fxlm.txt` on the build host:
`python3 -I tools/mesa/fxproof.py gpu1.txt gpu2.txt fxlm.txt`. It also prints the composing time per frame and the
driver's kernel memory, so the same three files compare before and after an update.
