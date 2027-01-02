# Smooth video playback

`run.sh` (host, seconds): `playsim.fi` plays a generated 360p clip in real time with the player's media core and
sync decision; no frame may be dropped, a stalled run must drop. It also checks that the viewer is built with
`prog_opt` (`tools/lib/firnenv.sh`) and that only the window loop sleeps.

Not covered: drawing and compositing. Measure those on a device with `viewer -t <file>` and `/proc/frames`.
