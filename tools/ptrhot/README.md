# tools/ptrhot

Gate `ptrhot`: a board without an i8042 (Surface Laptop 4) and a USB mouse plugged in after boot.

- `run.sh` boots a stick image in QEMU with the word `ps2gone`, waits for the login screen, hot-plugs `usb-mouse` over QMP and moves it.
  Passes when the serial log shows `ps2m: adopted bounds WxH` (`gfx.mouse_ensure_bounds` on the first pointer event).
- Counter-proofs: no mouse -> no adoption; `OLD_STICK_IMG=<image built before the fix>` -> no adoption (pointer stuck at 0,0).
- `drive.py` is the monitor/QMP driver. `/proc/inputdiag` shows the pointer as `ptr x= y=`.

Usage: `STICK_IMG=<osum-usb.img> [OLD_STICK_IMG=<old image>] [READY_MARKER=<serial line>] bash tools/ptrhot/run.sh`

Images with an autologin account (universal profile) never show the login screen: pass `READY_MARKER='glogin: klogd pid='`.
