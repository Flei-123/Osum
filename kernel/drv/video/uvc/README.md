# video/uvc

USB Video Class camera driver: negotiate a frame format and stream frames over isochronous IN.

- Files: uvstate.fi (state cells in the audio state page 0x700.., buffer layout), uvgrab.fi (buffer, PROBE/COMMIT, packet slots,
  bind-time capture of one frame, frame sanity check, FNV hash), uvcap.fi (capture state of the streaming half: buffer table, stream flags,
  in the control page of the driver buffer), uvstream.fi (continuous isoc ring: PROBE/COMMIT for the chosen frame, smallest sufficient alt
  setting of the opened endpoint, packet pump, frame assembly into the queued V4L2 buffers, stop/unplug).
- Caller: kernel/usb/usb/usbuvc.fi (config walk with lib/uvc, endpoint setting choice, bind-time capture of one frame, unplug);
  class 0E binding lives in usbdev.fi (`wanted`, `driver_for`) and usbbind.fi. The V4L2 layer in `../v4l2` is the only user of uvstream.
- xHCI: `xhci.isoc_lencell` makes every completed TD store its length (`LEN_DONE`, `LEN_ERR` for error completion codes) below its buffer,
  `xhci.isoc_flush` empties the ring before the interface goes back to alt 0 (QEMU asserts on isoc TDs for a vanished endpoint).
- Streaming rules: 12 TDs in flight (the endpoint ring has 16 TRBs); `uvstream.pump` runs from the idle loop (`v4l2dev.idle`) and from every
  blocking wait; frames the assembler finishes while no buffer is queued are counted (`S_OVERRUN`) and dropped; a TD with an error code taints
  its frame; a frame must have the exact YUY2 size or valid JPEG markers.
- Limits (honest): the endpoint is opened at bind time for the default frame (640x480 or the nearest), so only frames whose PROBE payload fits that
  setting can stream (others: STREAMON fails with ENOSPC); pumping at idle/interrupt rate cannot keep a 16 TRB ring full at 125 us microframes
  (needs an interrupt-driven refill); no SuperSpeed companion bursts; nothing proven on real silicon (HP 05c8, Surface 045e:0990).
- Gates: tools/uvc/qemu.sh (usbredir camera model tools/usbredir/uvcmodel.py), tools/uvc/guest.sh, tools/uvc/run.sh (host protocol half).
