# user/camcli

Client side of V4L2 for the camera tools: ioctl numbers, REQBUFS/QUERYBUF/mmap/QBUF/STREAMON, poll, FNV hash of a frame.

- Files: v4l2cli.fi (thin helpers over raw syscalls, no policy).
- Caller: kernel/user/camsnap.fi (`/bin/camsnap`, frame grabber and contract checks).
- Tests: tools/uvc/guest.sh (gate `v4l2guest`).
