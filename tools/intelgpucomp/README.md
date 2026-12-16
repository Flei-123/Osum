# tools/intelgpucomp

Gate `intelgpucomp` (`run.sh`): boots the desktop in QEMU with the test word `intelgpucompsw` and checks the serial line
`igcomp: selftest ops=N declined=M equal=1` of `kernel/drv/gpu/intel/igcompsw.fi`. A software accelerator takes every
eligible rectangle of a scripted sequence of `fb.fill` / `fb.blit` calls and declines every third one; the buffer drawn
that way must equal the buffer the plain CPU loops draw. Two counter-proof trees (wrong colour in the accelerator,
source and destination swapped in `fbdraw.blit`) must print `equal=0`.

The policy behind the hook (which rectangles go to the copy engine) is gated on the host: `tools/intelgpu/comppolicy.fi`.
Hook and design: `docs/INTEL-GPU.md` section 19.7.
