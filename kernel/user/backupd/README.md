# kernel/user/backupd

The daily backup service behind `/bin/backupd` (facade: `kernel/user/backupd.fi`, started by init).
The settings page `settings/setbackup.fi` talks to it through `bkconf` only.

- `bkconf`: `/etc/backup.conf` (choices) and `/etc/backup.state` (results).
- `bkrun`: whether a pass is due, one pass, notifications.
- `bkusb`, `bkremote`: the two targets (drive recognised by its id, SMB share via a local spool).
- `bkfiles`: shared path and listing helpers.

Rules: `lib/backup/bakpolicy.fi`. Store: `kernel/user/bstore`.
Gates: `tools/autobackup/run.sh`, `tools/autobackup/smb.sh`.
