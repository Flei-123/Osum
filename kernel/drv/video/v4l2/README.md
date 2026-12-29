# video/v4l2

V4L2 capture layer on top of the UVC streaming driver: the ioctls an application needs to open `/dev/video0`,
negotiate a format, map buffers and stream.

- Files: v4l2uapi.fi (ioctl numbers, structure sizes and field access of the 64 bit uAPI), v4l2fmt.fi (QUERYCAP, ENUM_FMT,
  ENUM_FRAMESIZES, ENUM_FRAMEINTERVALS, G/S/TRY_FMT, G/S_PARM, inputs; formats come from the parsed UVC descriptors: YUYV and MJPEG),
  v4l2buf.fi (REQBUFS/QUERYBUF/QBUF/DQBUF, STREAMON/OFF, poll mask, mmap offsets; buffers are contiguous frame runs wrapped
  as owned shm objects, so a mapping outlives the descriptor safely), v4l2ioctl.fi (`run` on a kernel argument buffer,
  `dispatch` with copy-in/out and the blocking DQBUF wait), v4l2dev.fi (open/close, poll, mmap lookup, idle hook),
  v4l2gone.fi (close flag: fs.file cannot import the driver).
- Callers: kernel/sys (`sxdosum` ioctl, `sysfd` open, `sysevent` poll, `sysmem` mmap, `sysfile` fstat rdev), kernel/fs
  (`devfs` + `devvideo` node, `file` close hook), kernel/tasks.fi (idle loop calls `v4l2dev.idle`).
- Rules: one open descriptor; S_FMT and REQBUFS are refused while streaming (EBUSY), S_FMT also while buffers exist;
  DQBUF sleeps until a frame completes (the USB completion path refills the ring and kicks the pollers) unless O_NONBLOCK; unplug makes DQBUF fail with ENODEV and poll report
  POLLERR|POLLHUP; ioctls with a wrong structure size fail with ENOTTY.
- Not done: read()/write() I/O, USERPTR/DMABUF, controls (VIDIOC_QUERYCTRL, brightness, ...), frame interval selection,
  multi-planar and metadata nodes, more than 4 buffers, frames above 4 MiB.
- Tests: `tools/uvc/qemu.sh` (cases v4l2*, kernel self-test `uvcstream` in kernel/init/bootv4l2.fi), `tools/uvc/guest.sh` (real
  syscalls through `kernel/user/camsnap.fi`).
- `/dev/video0` is 0666 (`fs/devvideo`): the desktop user opens it directly; gate step `camsnap desktop` in tools/uvc/guest.sh.
