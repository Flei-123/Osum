# tools/autobackup

- `run.sh`: rules on the host, then QEMU: back up to a drive, cut run, missing and full drive, damaged
  backup, restore onto a blank disk and compare checksums.
- `smb.sh`: the same service against a Samba server on the host.
- `host.fi`: host test of `lib/backup/bakpolicy.fi`.

Both scripts need QEMU; start them through `/root/jarvis/bin/heavy`.
