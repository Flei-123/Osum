# video/uvc

USB Video Class camera driver, capture half: negotiate a frame format and pull frames over isochronous IN.

- Files: uvstate.fi (state cells in the audio state page 0x700.., buffer layout), uvgrab.fi (buffer, PROBE/COMMIT, isoc IN capture loop, frame sanity check, FNV hash).
- Caller: kernel/usb/usb/usbuvc.fi (config walk with lib/uvc, endpoint setting choice, bind-time capture of one frame, unplug); class 0E binding lives in usbdev.fi (`wanted`, `driver_for`) and usbbind.fi.
- xHCI: `xhci.isoc_lencell` makes every completed TD store its length below its buffer, `xhci.isoc_flush` empties the ring before the interface goes back to alt 0 (QEMU asserts on isoc TDs for a vanished endpoint).
- Not done: a /dev/video node and continuous streaming (only one frame is captured at bind time), MJPEG decode, SuperSpeed companion bursts, real hardware (HP 05c8, Surface 045e:0990).
- Gate: tools/uvc/qemu.sh (usbredir camera model tools/usbredir/uvcmodel.py), tools/uvc/run.sh (host protocol half).
