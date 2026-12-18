# uvc gates

- run.sh (`uvc`): host-only protocol half, lib/uvc/uvc.fi against tools/uvc/oracle.fi (descriptor parse, probe/commit, frame assembler, YUY2).
- paths.sh (`uvcpaths`): static, one stream start path (PROBE/COMMIT, retune, streaming SET_INTERFACE called from `uvstream.start_controlled` only, the bind never streams) with three negative controls.
- mutant.sh (`uvcmutant`): counter-proofs of uvcqemu on a copy of the tree (mutant `noretune`: the endpoint context stays at the largest setting -> the camera model stops sending, cases ok/surfacehb/hpfat/v4l2 must go red).
- qemu.sh (`uvcqemu`): the kernel driver (kernel/drv/video/uvc, kernel/usb/usb/usbuvc.fi) against the usbredir camera gadget `tools/usbredir/uvcmodel.py`
  (profile `uvc`, fault modes `--uvc bigpayload|widen|errbit|dropper` (`widen`: PROBE asks for the largest setting while the descriptor numbers arm a smaller one, the 04f2:b71f bind failure); formats: YUY2 160x120 and 80x60, MJPEG 160x120). QEMU 7.2 has no usb-camera, so the gadget is the camera.
  The bind cases boot with `uvcstream uvcgrab=1` (kernel/init/bootv4l2.fi `grab_one`: one stream start through the V4L2 layer, one frame, stop; serial lines `usb: uvc isoc/frame/failed`). The camera model reads the guest's xHCI endpoint context through the QEMU monitor (`--qemu-monitor`, tools/usbredir/xhcictx.py) at every stream start and stops sending when it does not match the selected alt setting (real controllers answer with a Transaction Error). Cases: ok, bigpayload, errbit, dropper, unplug, nodev, hpcam (profile `uvc-hp`, `--uvc hp`: IAD, six alt settings), hpbig (the same with 13 extension units: 637-byte configuration, all alt settings behind byte 512; needs the full descriptor re-read), ircombo (a second function, IR sensor with Y8 only, next to a working camera: own state `noformat`, never `busy`), hpfat (profile `uvc-hpfat`: PROBE asks 3072 B,
  the driver commits the computed YUY2 payload, lib/uvc/uvcbw.fi, r1376), hpslow (hpfat answering SET_INTERFACE after 1 s; uvgrab waits 5 s like Linux), surface (UVC 1.5 camera taking only 48 byte PROBE/COMMIT blocks, bcdUVC decides the length) and v4l2, v4l2unplug, v4l2errbit, v4l2drop, v4l2big
  (boot word `uvcstream`: kernel/init/bootv4l2.fi drives the V4L2 layer through `v4l2ioctl.run`). Keep logs with `UVCQEMU_KEEP=<dir>`; run against a prebuilt older kernel with `UVCQEMU_KERNEL=<image>` (counter-proof).
- guest.sh (`v4l2guest`): the same camera through real syscalls: `kernel/user/camsnap.fi` in the guest (open, ioctl, mmap, poll), contract checks
  and three stream runs. Keep logs with `V4L2GUEST_KEEP=<dir>`.
- Not covered: real silicon, microframe-rate ring refill, unplug through the syscall path (kernel self-test covers it).

Self-test lines `v4l2: t<step> <a> <b> <c hex>` (uvcqemu):

| step | a | b | c |
|------|---|---|---|
| 1 | open error | | |
| 2 | QUERYCAP error | capabilities | device_caps |
| 3 | formats listed | first fourcc | second fourcc |
| 4 | frame sizes of YUYV | width of size 0 | width of size 1 |
| 5 | S_FMT error | width<<16 \| height | fourcc |
| 6 | contract violations refused (4 expected) | | |
| 7 | REQBUFS + QBUF + STREAMON errors | | |
| 8 | poll mask right after STREAMON | poll mask with a frame | |
| 9 / 20 / 30 | frames dequeued (YUYV 160x120 / MJPEG / YUYV 80x60) | frames equal to the first | hash of the first |
| 10 / 21 / 31 | sequence gaps | bytes of the first frame | error of the run |
| 11 | STREAMOFF + REQBUFS 0 errors | | |
| 12 | stream restart errors | collect error | frames before unplug |
| 13 | DQBUF errno after unplug | poll mask | |
| 14 | camera still present | buffers still allocated | |
