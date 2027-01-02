# Smooth video playback

`run.sh` (host, seconds): `playsim.fi` plays a generated 360p clip in real time with the player's media core and
sync decision; no frame may be dropped, a stalled run must drop. It also checks that the viewer is built with
`prog_opt` (`tools/lib/firnenv.sh`) and that only the window loop sleeps.

Not covered: drawing and compositing. Measure those on a device with `viewer -t <file>` and `/proc/frames`.

`device.sh <clip> <seconds>` is the device run (untested on hardware so far): copy it and a clip to the device and
start it with `/bin/busybox sh`. Make clips with
`ffmpeg -f lavfi -i testsrc2=size=1920x1080:rate=60 -t 20 -c:v libx264 -pix_fmt yuv420p clip.mp4`.
