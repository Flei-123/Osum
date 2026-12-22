# OFS journal internals

`kernel/fs/ofsj.fi` is the only entry point (transactions, group commit, read
overlay); the modules here are private to it.

- `jstate.fi`: on-disk layout, per-volume state, the abort flag.
- `jmap.fi`: hash index from home block to transaction slot.
- `jcommit.fi`: journal body, commit record, checkpoint, release.
- `jreplay.fi`: mount-time replay.

Rule: the journal area is reused only after the checkpoint is confirmed
(`blk.flush` true and no loss counted since the transaction started). Any device
error aborts the journal: the volume is read-only until the next mount, which
replays it.

Gates: `jfault` (`tools/fsrobust/fault`, host sweep of write/flush faults),
`fsrobust` (QEMU kills and a bad sector).
