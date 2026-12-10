# lib/uvc

USB Video Class protocol half, no USB traffic, testable on the host.

- `uvc.fi`: configuration descriptor parser, frame/endpoint choice, PROBE/COMMIT block, frame assembler, YUY2 conversion.
- `uvcbw.fi`: payload estimate for uncompressed streams (Linux UVC_QUIRK_FIX_BANDWIDTH), used when a camera's PROBE
  answer fits no endpoint setting.
- Callers: the kernel driver `kernel/drv/video/uvc/` and `kernel/usb/usb/usbuvc.fi`.
- Gates: `uvc` (`tools/uvc/run.sh`, host oracle + mutants), `uvcqemu` (`tools/uvc/qemu.sh`, driver against the usbredir camera model).
