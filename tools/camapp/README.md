# tools/camapp

Gate `camapp`: the Camera app in a QEMU guest (`tools/design/eh6.sh`, `wigapp=/bin/camera`) with the usbredir UVC gadget
(`tools/usbredir/uvcmodel.py`, YUY2 160x120 / 80x60).

- `run.sh [live none scales mut]` scenes: `live` (preview hash, shutter -> PNG read back, thumbnail opens it, resolution flyout -> 80x60),
  `none` (no camera: empty page, Try again), `scales` (screenshot runs at scale 1.5 dark and 2 light), `mut` (counter-probe: a tree whose
  conversion leaves the alpha at 0 must turn `preview_pixels` red). `CAMAPP_KEEP=<dir>` keeps serial logs and screenshots.
- `check.py` verdicts from the serial lines (`camera: ...`, see `kernel/user/camera/camtrace.fi`); it recomputes the expected pixel hash
  independently from the gadget's test frame.
- `live.txt`, `none.txt`, `shots.txt` the drehbuch scripts (`camrect<name>` clicks use the rectangles of `camrects.fi`).
- Not covered: real silicon, the busy page (needs a second process holding `/dev/video0`).
