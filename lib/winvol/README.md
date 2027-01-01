# lib/winvol

What ring 3 hands the kernel when it mounts a foreign Windows volume (`mount` data argument).

- `mountdata.fi`: record with the owner of the mount and, for BitLocker, the volume description and key.
- Writer: `kernel/user/winvol`. Reader: `kernel/fs/volio.fi`. Gate: `tools/windrive`.
