# uvc gates

- run.sh (`uvc`): host-only protocol half, lib/uvc/uvc.fi against tools/uvc/oracle.fi (descriptor parse, probe/commit, frame assembler, YUY2).
- qemu.sh (`uvcqemu`): the kernel driver (kernel/drv/video/uvc, kernel/usb/usb/usbuvc.fi) against the usbredir camera gadget `tools/usbredir/uvcmodel.py`
  (profile `uvc`, fault modes `--uvc bigpayload|errbit|dropper`). QEMU 7.2 has no usb-camera, so the gadget is the camera.
  Cases: ok, bigpayload, errbit, dropper, unplug, nodev. Keep logs with `UVCQEMU_KEEP=<dir>`.
- Not covered: real silicon, a /dev/video node, continuous streaming.
