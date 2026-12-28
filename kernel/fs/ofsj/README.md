# OFS journal internals

`kernel/fs/ofsj.fi` is the only entry point (transactions, group commit, read
overlay); the modules here are private to it.

- `jstate.fi`: on-disk layout, per-volume state, the abort flag.
- `jmap.fi`: hash index from home block to transaction slot.
- `jcommit.fi`: journal body, commit record, checkpoint, release.
- `jreplay.fi`: mount-time replay.
- `jdata.fi`: data=ordered bookkeeping (flush before commit, freed blocks).

Rule: the journal area is reused only after the checkpoint is confirmed
(`blk.flush` true and no loss counted since the transaction started). Any device
error aborts the journal: the volume is read-only until the next mount, which
replays it.

File contents are never journaled; see `docs/OFS-JOURNAL.md`.

Gates: `jfault` (`tools/jfault`, host sweep of write/flush faults),
`fsrobust` (QEMU kills and a bad sector).

Loops that write many blocks keep `ofsj.STEP_RESERVE` slots free and commit a chunk below it; otherwise the transaction runs full and `write(2)` comes back short. Gate: `tools/storebig`.
