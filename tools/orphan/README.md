# orphan gate

Power cut while files without a name are still open or mapped (`kernel/fs/fs/fscorphan.fi`): the next boot must give
their inodes and blocks back and leave every other file alone.

- `run.sh` — host side: boots, cuts the power (SIGKILL of QEMU), inspects the image, boots again.
- `t_orphan.c` — guest side (`prep`, `hold`, `churn`).
- `inspect.py` — allocation state of the image; fsck does not count nameless inodes.
