# kernel/user/winvol

Helpers of `/bin/winvol` (`../winvol.fi`, installed setuid root): the internal Windows drives.

- `wvscan.fi`: partitions of the internal disks, what is on them, their labels.
- `wvunlock.fi`: BitLocker metadata from the raw device, unlocking, the mount data for the kernel.
- `wvauth.fi`: the password question of non-root callers.

Callers: the file manager (`explorer/expvolume.fi`). Secrets arrive on stdin, never on the command line.
Gate: `tools/windrive`.
