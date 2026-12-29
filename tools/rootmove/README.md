# tools/rootmove

Gate for "more room beside another system" (`lib/disks/rootgrow.fi`, `kernel/block/rootmove.fi`,
`kernel/fs/fsregrow.fi`) and for the encrypted install beside it with its boot prompt.

* `run.sh`: entry point (`ORACLE_ONLY=1` for the seconds-long host part).
* `oracle.fi`: host checks of the partition logic on the Surface's layout, power cut after every write.
* `guest.sh`: QEMU helpers. `disk.py`: host view of the test disk.
