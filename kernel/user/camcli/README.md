# user/camcli

Client side of V4L2 for the camera tools: ioctl numbers, REQBUFS/QUERYBUF/mmap/QBUF/STREAMON, poll, FNV hash of a frame.

- Files: v4l2cli.fi (thin helpers over raw syscalls, no policy; silent `negotiate_format` + `frame_size_at` for the camera app, `set_format` prints).
- Callers: kernel/user/camsnap.fi (`/bin/camsnap`, frame grabber and contract checks), kernel/user/camera/ (the Camera app).
- `camsnap desktop` runs the stream the way a desktop app does (uid 1000, poll + non-blocking DQBUF, naps, busy CPU).
- Tests: tools/uvc/guest.sh (gate `v4l2guest`).
