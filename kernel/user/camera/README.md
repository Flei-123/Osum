# user/camera

Modules of the Camera app (`kernel/user/camera.fi`, app id `camera`, bundle `assets/apps/camera.osp`). The window is a fUi scene
tree (`fuiscene`); icons come from `fui.ds_icons` (`dsword`), the focus ring from `fuiscene.focus_ring` (= `render.focus_ring_around`).

- `camdev.fi` the only V4L2 user: scan `/dev/video0..3`, open + stream one camera, newest frame as opaque XRGB, size switch.
  States: live, none (no node / unplugged), busy (EBUSY: another program holds it), denied (EACCES/EPERM),
  open failed (any other open errno), bandwidth (STREAMON ENOSPC), fail (no stream).
- `camconv.fi` YUYV (`lib/uvc` `yuy2_to_xrgb`) and MJPEG (`kernel/user/jpeg.fi`) to XRGB with alpha 0xFF.
- `camres.fi` frame sizes of the open camera (`ENUM_FRAMESIZES`) and the text blob of the resolution flyout.
- `camsave.fi` `<home>/Pictures/Camera/Camera_YYYYMMDD_HHMMSS.png` (`knownfolders.CAMERA`; accounts without a home use `/data`), PNG writer, read-back check for the gate.
- `camthumb.fi` 64x48 thumbnail of the last photo.
- `camview.fi` live page (preview, control rail: settings, camera switch, photo/video, shutter, thumbnail); `camempty.fi` the empty
  pages (one per state); `camshutter.fi` shutter tile painter; `camkeys.fi` control keys + window size; `camstr.fi` message keys.
- `camtrace.fi` / `camrects.fi` serial trace lines and control rectangles for the gate (only with `/etc/uitrace`).
- Entry point `../camera.fi` (event loop, shutter, flyout, thumbnail click opens the photo through `handler.open_target`).
- Limits: the driver offers one camera node (`/dev/video0`), so the switch button only appears once more nodes exist; video recording is
  not implemented (the button is disabled with a tooltip); photos are PNG only; the gadget's MJPEG frame is filler, so the JPEG path is untested here.
- Tests: `tools/camapp/run.sh` (gate `camapp`).
