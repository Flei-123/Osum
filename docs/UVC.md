# UVC camera (r809) -- protocol half

`lib/uvc/uvc.fi` + gate `tools/uvc/run.sh` (87 checks, 12 mutation controls).

Done (host-testable): configuration descriptor parse (VC/VS interface, MJPEG + uncompressed
formats, frames, isoc alternate settings incl. high-bandwidth multiplier, bulk streaming),
`pick_frame`/`pick_alt`, 26 byte VS_PROBE/VS_COMMIT build + answer validation, payload-header
frame assembler (FID, EOF, ERR, overflow), `jpeg_ok`, `yuy2_to_xrgb`.

Driver (7.12.): `kernel/usb/usb/usbuvc.fi` + `kernel/drv/video/uvc/` bind class 0x0E (VC interface), parse the configuration with `lib/uvc`,
arm the endpoint (the bind does NOT stream: no LED, no boot time). Every stream start (`uvstream.start_controlled`, V4L2 STREAMON; 18.12.) does PROBE/GET_CUR/COMMIT, picks the smallest isoc alt setting that carries the committed payload, re-announces the endpoint context for exactly that setting (`uvctx.retune`), SET_INTERFACE, queues isoc IN TDs. The gates print one frame with boot word `uvcstream uvcgrab=1`: serial line `usb: uvc frame: <ix> kind=<4 yuy2|6 mjpeg> bytes=<n> hash=<fnv1a64> payload=<n>`; failures `usb: uvc failed: <why>`
(4 probe, 5 commit, 6 payload above endpoint, 7 set interface, 8 no frame, 9 timeout, 10 endpoint retune). Gate `tools/uvc/qemu.sh` (usbredir camera gadget, bit-exact frame, endpoint context checked by the model), `tools/uvc/paths.sh` (one start path), `tools/uvc/mutant.sh` (counter-proof: retune disabled -> red).

Streaming + V4L2 (8.12., r1312): `kernel/drv/video/uvc/uvstream.fi` keeps 160 isoc TDs in flight, refilled from the USB completion path, and assembles frames into queued buffers;
`kernel/drv/video/v4l2/` offers `/dev/video0` (QUERYCAP, ENUM_FMT/FRAMESIZES/FRAMEINTERVALS, G/S/TRY_FMT, G/S_PARM, REQBUFS/QUERYBUF/QBUF/DQBUF with MMAP,
STREAMON/OFF, poll; YUYV and MJPEG). Gates `uvcqemu` (cases v4l2*) and `v4l2guest` (`/bin/camsnap`). Details: `kernel/drv/video/v4l2/README.md`.

NOT done (honest): no MJPEG decode, no SuperSpeed burst (companion descriptor),
nothing on real silicon since the single start path (HP 05c8:080b/0396, Surface 045e:0990, Lenovo 04f2:b71f), one camera at a time and one `/dev/video0` (a second function is `busy`, an IR function without YUY2/MJPEG is `noformat`), the interrupt-driven refill is not yet proven at microframe rates.

Findings for the driver (6.12.):
- An unbound class 0x0e device fails `usbbind.configure` (no driver -> `false`) and is retried on every rescan (Surface: ATTACH-FAIL loop on port 6); binding `DRV_UVC` ends that churn.
- Bind point: `usbdev.parse` picks the first alt-0 interface of the best rank (`iface_rang`); a camera needs its own rank/driver entry in `usbdev.driver_for` + `wanted`, and the whole configuration buffer goes to `uvc.parse_config` in the walk (like `iso_data`).
- `xhci.iso_event` only sums bytes per endpoint (`ISO_BYTES`); the assembler needs the byte count of each TD, so a per-TD length ring in the isoc record is required before `asm_feed` can run.
- Test device: a `usbredir` profile in `tools/usbredir/usbdev.py` (descriptors, PROBE/COMMIT answers, iso IN packets) -- no QEMU 7.2 `usb-camera`.

## HP camera bring-up findings (r1355, 9.12.)

- At the HP `/dev/video0` stayed absent while `/proc/drivers` showed `usb-drv16 bound`: the bind stopped silently (serial-only messages). Every
  bind stop is now visible: `/proc/usb` `uvc:` lines, serial `usb: uvc bind:`, klog `usb-uvc` (see `kernel/drv/video/uvc/README.md`).
- Proven in code: the shared USB descriptor buffer holds 512 bytes (`walk_configs` clamps `total`), a camera with extension units and many frame
  sizes (wTotalLength above 512) lists its isochronous alt settings last -> `parse_config` found no endpoint -> no attach. `usbuvc.data` now re-reads
  the whole descriptor into the driver buffer. Not proven on the HP (its descriptor was never dumped).
- Also fixed: endpoint-setting fallback was a no-op (`pick_alt(rec, 0xFFFF)`), now the largest setting and PROBE decides; MAX_ALT 8 -> 12;
  the default frame prefers YUY2, then MJPEG, so a Y8/NV12 IR sensor (05c8:0396) no longer takes the single camera slot with frames the check rejects.
- Still single camera: the second camera function reports `step=busy`; a function without a YUY2/MJPEG format (HP IR 05c8:0396) reports `step=noformat` whatever order they bind in (judged in a scratch record).

## Device measurement after the single start path (18.12.)

Commands per device (device shell `tools/qa/hw_walk/bridge.py`, camera app or `/bin/camsnap`; `/proc/usb` uvc line):
- Bind alone: `grep uvc /proc/usb` -> `step=armed` (no stream, LED off). Opening the camera (camsnap or the app) turns it to `step=streamed`, or `step=failed why=N`.
- HP 05c8:080b: `grep uvc /proc/usb` before and after `/bin/camsnap 5 default 0 0 /tmp/a.bin`; expect `step=streamed ... 640x480`, `bytes>0`, `err=0`; IR function 05c8:0396 `step=noformat`.
- Surface 045e:0990: same; `step=streamed` proves the retune (context for the 0x1350 setting); on `why=9` read the `prof` and `altab` fields (docs above) and compare the Max Packet/Burst of the endpoint context with `altab`.
- Lenovo 04f2:b71f: same; the PROBE answer may exceed the armed setting (widen), expected `streamed` with `alt=` of the widened setting.
