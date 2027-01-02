# tools/lib

Shared parts of gates and test beds.  A gate sources these instead of carrying its own copy.

- `firnenv.sh` / `firnenv.py` -- the pinned compiler: `$FIRNC` (with the object cache in front), `$FIRNC_REAL` (without),
  `firnenv_prepare_old_tree` for counter runs in an old tree.
- `userprog.sh` -- `up_build_bed`: the programs of a test bed, several at once, only what is out of date.
- `jobs.sh` -- `job_slot` (cap for background jobs) and `guest_start` (independent guests of a gate, at most 3).
- `vmstop.sh` -- `osum_vm_stop`: ends the machine when its driving script is done.
- `guestpointer.py` -- where the mouse pointer of a running guest is (used by `tools/design/drive.py`).
- `summary.sh` -- counts and prints the verdict of a gate.
- `ocrfaint.py` -- brings faint labels out for Tesseract in picture judges.
- `mutant.sh` / `mutant.py` -- counter-proof: change one source line in a copy and expect red.
- `qemu.sh`, `guestclock.sh`, `kernelbase.sh`, `stick-img.sh`, `instgui.sh` -- machine options, clock, load address, stick image,
  installer.
- `kernellink.sh` -- `kernel_link`: the one way to link the kernel image (gate `kernellink`).
- `oldtree.sh` -- `old_tree`: the one way to unpack an older revision for a counter build.
- `tmpdir.sh` -- temp folders; `link_tree`: the one way to hard-link a tree into one (copies across file systems).
- `with-image.sh` -- builds a test image and hands it to a gate that takes one as its argument (`tools/qa/runners.tsv`).
- `opkstart.py` -- `system_start`: the `start` line of Linux app packages; it runs the launcher of the system, never a copy.
- `lock.sh`, `pidkill.sh`, `sched-check.sh` -- locks, process trees, scheduling class.

Gates: `progcache` (compiler cache), `newestsrc` (one shared program build), `unify` (no private copies of these parts).
