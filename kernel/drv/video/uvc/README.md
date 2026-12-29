# video/uvc

USB Video Class camera driver: negotiate a frame format and stream frames over isochronous IN.

- Files: uvdiag.fi (per-camera bind record: step the bind or the last stream start stopped at + the numbers it used; read by `kernel/fs/procfs/pfuvc.fi`), uvreport.fi (the serial/klog lines of that record, shared by bind and stream start), uvstat.fi (what the isoc pipe did during the last stream, see "Isoc diagnosis"), uvstate.fi (state cells in the audio state page 0x700.., buffer layout), uvgrab.fi (buffer, PROBE/COMMIT, packet slots,
  frame sanity check, FNV hash), uvctx.fi (`retune`: endpoint context for the chosen setting), uvwin.fi (every xHCI call in the window of the controller that owns the camera), uvcap.fi (capture state of the streaming half: buffer table, stream flags,
  in the control page of the driver buffer), uvstream.fi (continuous isoc ring: PROBE/COMMIT for the chosen frame, smallest sufficient alt
  setting of the opened endpoint, packet pump, frame assembly into the queued V4L2 buffers, stop/unplug).
- Caller: kernel/usb/usb/usbuvc.fi (config walk with lib/uvc, endpoint setting choice, arming the endpoint, unplug; the bind NEVER streams, the camera LED stays off until an application opens the camera);
  class 0E binding lives in usbdev.fi (`wanted`, `driver_for`) and usbbind.fi. The V4L2 layer in `../v4l2` is the only user of uvstream.
- ONE stream start (`uvstream.start_controlled`, called by V4L2 STREAMON and nobody else): PROBE/COMMIT for the chosen frame (`uvgrab.negotiate_frame`),
  smallest setting that carries the committed payload (`uvgrab.choose_alt`), `uvctx.retune` (the endpoint context matches exactly that setting),
  SET_INTERFACE, ring. Every failure goes through `start_failed` (serial `usb: uvc failed: <why>`, bind record step `failed`); the first frame turns the
  record to `streamed`. Gate `tools/uvc/paths.sh` turns red when a second caller of PROBE/COMMIT, retune or a streaming SET_INTERFACE appears, or the bind streams.
- Setting choice: the descriptor numbers arm a setting at bind time (usbuvc.fi `pick_setting`), but the xHCI endpoint context is built for the
  LARGEST setting of that endpoint (`context_setting`). PROBE then decides: `uvgrab.fit_payload` moves up to the smallest setting that carries the
  device answer (`uvgrab.choose_alt`, shared with `uvstream`) before it falls back to the computed payload. Without that, a camera whose PROBE answer
  exceeds the armed setting failed the bind with step 9 / why 6 (Lenovo 04f2:b71f); gate case `widen` in tools/uvc/qemu.sh.
- xHCI: `xhci.isoc_lencell` makes every completed TD store its length (`LEN_DONE`, `LEN_ERR` for error completion codes) below its buffer,
  `xhci.isoc_flush` empties the ring before the interface goes back to alt 0 (QEMU asserts on isoc TDs for a vanished endpoint).
- Streaming rules: the ring is refilled in ONE place, `uvstream.pump`, called by `usbbind.service` right after USB completions were taken
  (xHCI interrupt, or the poll pass without one). Readers, poll() and the idle loop never feed it. 160 packets are in flight
  (20 ms of high speed microframes; Linux uvcvideo has 5 URBs x 32) on a 256 TRB ring of their own (`xhci` `X_ISORING`); each TD
  interrupts, moderated to 1 ms (IMOD). Frames that finish while no buffer is queued are counted (`S_OVERRUN`) and dropped; a TD with
  an error code taints its frame; a frame must have the exact YUY2 size or valid JPEG markers.
- Limits (honest): the endpoint context is built at bind time for the largest setting of the endpoint, so only frames whose PROBE payload fits a setting of
  that endpoint can stream (others: STREAMON fails with ENOSPC); one camera at a time (global driver state, one `/dev/video0`; a second function gets `busy`,
  a function without a YUY2/MJPEG format such as an IR sensor gets `noformat`, judged in a scratch record so it never disturbs the streaming camera);
  no SuperSpeed companion bursts; interrupt refill not yet proven on real silicon (HP 05c8, Surface 045e:0990, Lenovo 04f2:b71f: commands in docs/UVC.md).
- Gates: tools/uvc/qemu.sh (usbredir camera model tools/usbredir/uvcmodel.py; the model reads the endpoint context the guest built and refuses packets that do not match the selected setting), tools/uvc/guest.sh, tools/uvc/run.sh (host protocol half), tools/uvc/paths.sh (one start path), tools/uvc/mutant.sh (counter-proofs).

## Bind diagnostics (r1355)

Every camera function that reaches the UVC bind gets a record (uvdiag, up to 4). Three views, same facts:
- `/proc/usb` line `uvc: <vid>:<pid> slot=N step=<name> why=N cfg=<read>/<wire> fmts=N frames=N alts=N frame=<ix> <w>x<h> alt=N wmax=0x<hex> ivl=N need=N payload=N owner=0|1`
- serial `usb: uvc bind: id=0x.. pid=0x.. step=N why=N cfg=<read>/<wire> alts=N alt=N wmax=0x..`
- klog source `usb-uvc` (`uvc bind id,step+why:`, `uvc cfg read,wire`).

Steps (uvdiag.ST_*): none, busy (another camera owns the single camera slot; judged after the descriptor, so a camera without a format says `noformat` first), nomem, cfgread (full descriptor unreadable), parse (no VS interface /
frame / IN endpoint), noformat (no YUY2 or MJPEG frame, e.g. Y8/NV12 IR sensor), noalt, armed (endpoint configured at bind, nothing streamed yet), streamed (a stream start delivered a frame),
failed (`why` = uvstate W_ code: 4 probe, 5 commit, 6 payload above endpoint, 7 set interface, 8 no frame, 9 timeout, 10 endpoint retune), unplugged.
`cfg=<read>/<wire>`: bytes read vs wTotalLength; the shared USB descriptor buffer is 512 bytes, `usbuvc.data` re-reads longer descriptors into the driver buffer (CFG_OFF).

## Isoc diagnosis (r1442)

`why=9` (timeout) only says that no frame passed; `uvstat.fi` snapshots the pipe before the capture ends. Two views: the tail of the `/proc/usb` uvc line
(`isoc cc=0x<cfg|last|bad> epst=N q=N ev=N bytes=N under=N miss=N err=N first=0x<head>/<len> short=N rej=N`) and the serial line `usb: uvc isoc: cfgcc=N ...`.
- `cfgcc` = completion code of Configure Endpoint (1 = success; 8 = bandwidth error would mean the endpoint never ran), `lastcc` / `badcc` = last TD event code / last
  event code that was not success or short packet (13 short packet is normal, TDs are longer than the camera payload).
- `epst` = endpoint state in the controller's output context (1 running, 2 halted, 3 stopped, 4 error, 0 disabled).
- `q` / `ev` / `bytes` = TDs queued / completed / bytes moved; `under` (ring underrun/overrun), `miss` (missed service), `err` (other bad codes).
- `first` = first four bytes and length of the first packet with data (a UVC payload header is `0c xx ...`); `short` = empty or failed packets, `rej` = frames refused by the size check.
Reading guide: ev=0 with epst=1 means the controller never serviced the TDs; ev large with bytes=0 means the camera sent empty packets (stream not started); bytes large but rej>0
means frames arrive damaged (lost TDs inside a frame: under/miss > 0).

## Packet profile (16.12.)

Surface 045e:0990 ended every bind with `why=9` and `bytes=260472 ev=16618 err=536 first=0x00008c0c/12`: totals alone cannot say whether the camera
sends payload headers only or whether data-bearing TDs fail on the controller. `uvhist.fi` adds, to the same `/proc/usb` uvc line:
- ` prof h=<n> m=<n> b=<n> f=<n>`: TDs by size (<=12 bytes = header only, <=1024, <2048, more); ` eof= erb= fid=`: header bits seen (EOF, ERR, FID toggles);
  ` data= err0= err1=`: 1 + TD number of the first TD with data, of the first and of the last erroneous TD (errors clustered in time vs spread).
- ` altab= <alt>:<ep>:<bytes per interval> ...`: every alternate setting of the streaming interface as parsed.
The cells are also fed while V4L2 streams (same `take_packet`). The bind-time capture now runs up to ~4.6 s (SPIN_LIMIT 40000) so a camera whose sensor warms up for seconds is not cut off.

## Endpoint retune (16.12., one path since 18.12.)

The xHCI endpoint context is built at configure time for the LARGEST setting of the camera's endpoint, before PROBE names the setting the stream needs.
`uvctx.retune` (called by `uvstream.start_controlled`, on every stream start) reads the packet size and burst from the controller's OUTPUT endpoint context and,
when they differ from the chosen setting, re-announces the endpoint (drop + add in one Configure Endpoint, like Linux on every alternate setting change; slot
context copied from the output context). No-op when the context already matches. A camera that streams a smaller setting than its context (Surface 045e:0990:
3 x 848 B in a context for 3 x 1024 B) otherwise looks like short packets inside a microframe (Transaction Error).
QEMU does not check this; the usbredir camera model does (`tools/usbredir/xhcictx.py` reads the guest's endpoint contexts through the QEMU monitor at every stream start;
a mismatch is a protocol violation and the model stops sending). Counter-proof: `tools/uvc/mutant.sh` (retune disabled -> cases ok, surfacehb, hpfat, v4l2 go red).
