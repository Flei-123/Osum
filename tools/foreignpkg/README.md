# tools/foreignpkg

Gate of `lib/foreignpkg`: `run.sh` (entry), `probe.fi` (host driver), `mkfixtures.py` (good and hostile packages).

`qemu/` (gate `foreignpkgqemu`, run through `bin/heavy`): `run.sh` boots a signed-in desktop whose image holds the
glibc runtime (`build.sh`, `mkimage.py`) and plays `install.txt`: double-click in the file manager, start from the menu, remove.
`demo.c` wraps the Wayland test client as the glibc program inside both packages.
