# tools/groupcommit

Gate for the journal's group commit: a change survives `kill -9` of QEMU after
`sync`, after a clean shutdown and after the idle flush; `nogroup` (one commit per
operation) is the counter-proof.

Run: `bash tools/groupcommit/run.sh` (`GC_KERNEL=<mb>` reuses a built kernel).
The `sync` case kills right at MARK, otherwise the idle flush would write the
change out and hide a sync(2) that does nothing.
