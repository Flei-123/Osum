# kernel/block

Block layer: device table and cache (`blk`), root selection (`rootsel`, `stickfind`, `bootpart`, `wechsel`), stick fallback to the RAM copy (`rootspare`, `rootnote`), write guards (`wlock`, `blkguard`).

- `ramsrc.fi`: `/dev/ram0` reads come from the boot RAM module while it is kept; `rootspare.release` keeps it when at least 1 GiB of frames is free, so the installer never reads the stick during the copy.
- Called from `kernel/init/bootroot.fi` and `kernel/fs/devfs.fi`.
- Gates: `stickinstall` (case 11 = stick drops out during the copy), `usbmscperf`, `mscstall`.
