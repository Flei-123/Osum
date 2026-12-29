# lib/backup

`bakpolicy.fi`: when a backup is due, which automatic snapshots are kept (7 days, 4 weeks, 6 months),
the power rule and the overdue warning. Pure code, used by `backupd` and `bstore/bsprune`.

Test: `tools/autobackup/host.fi` (part of `tools/autobackup/run.sh`).
