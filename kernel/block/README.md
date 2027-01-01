# kernel/block

Block layer: device table and cache (`blk`), root selection (`rootsel`, `stickfind`, `bootpart`, `wechsel`), stick fallback to the RAM copy (`rootspare`, `rootnote`), write guards (`wlock`, `blkguard`).
`roguard` refuses every write to a partition that is attached read only (internal Windows drives, set by `fs/volio`, checked in `blk/blkread` and `blk/blkwrite`; gate `tools/windrive`).
`rootmove` moves the root into a bigger partition before it is mounted (gate `tools/rootmove`).

- `ramsrc.fi`: `/dev/ram0` reads come from the boot RAM module while it is kept; `rootspare.release` keeps it when at least 1 GiB of frames is free, so the installer never reads the stick during the copy.
- Called from `kernel/init/bootroot.fi` and `kernel/fs/devfs.fi`.
- Gates: `stickinstall` (case 11 = stick drops out during the copy), `usbmscperf`, `mscstall`.

- `blkoff.fi`: closes the drives before a restart or power-off (NVMe shutdown, AHCI flush + standby). A new block driver adds its hook there. Gate `tools/blkoff`.
