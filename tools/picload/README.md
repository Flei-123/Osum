# tools/picload/

Tests of the shared picture loader (`kernel/user/picture/`).

- `run.sh` (gate `picload`, host): `oracle.fi` runs the loader as a host program on the pictures of
  `mkpictures.py`; `check.py` compares with Pillow and holds a memory ceiling per picture.
- `shots.sh <folder>`: the same pictures in the viewer in QEMU, screenshots and decode times (`walk.txt`).
