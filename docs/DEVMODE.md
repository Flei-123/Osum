# Dev mode (full remote access for JARVIS)

Dev mode lets JARVIS work on a device through the bridge without the per-path / per-command permission lists. It exists for development devices (HP, test VMs). It is never part of the public image.

## What it does
- Reads, writes and lists any path, runs any program with its full path (up to 7 words), screenshots without the local confirmation (`screenshot = always`), output up to 512 KiB, files up to 4 MiB.
- Every job is written to `/var/log/jarvisd.log` as `ok-dev` / `REJECTED-dev`; switching on and off is logged as `devmode ON` / `devmode OFF`.
- The taskbar shows a red `DEV` field while it is active (the `JARVIS` field has priority).
- The active marker `/var/jarvis/devmode-active` is a heartbeat: it holds the uptime in seconds of the last write. jarvisd rewrites it every 10 s (also while it sleeps or waits for a command). Readers (`jarvisctl dev`, the taskbar `DEV` field, `kernel/user/devmark.fi`) treat it as stale, and dev mode as not active, when it is older than 60 s or newer than the current uptime (left over from an earlier boot). A dead jarvisd therefore drops the `DEV` field within a minute.

## What stays locked (deny list, `kernel/app/jarvisd/jddev.fi`)
- Never readable or writable: `/secrets`, `/device`, `/state/session`, `/etc/shadow*`, `/etc/passwd*`, `/etc/machine-id`, `/etc/wlan.conf*`, `/etc/dbgsrv.token`, `/etc/odb.token`, `/etc/social`, `/config/vpn/keys`, `/etc/jarvis/device.key`, `/root/.ssh`.
- Never writable: the audit log, the stop marker `/var/jarvis/dev-off`, the active marker `/var/jarvis/devmode-active`, `/var/jarvis/pairing-ok`.
- Commands: refused if the program name contains `vault` or `jsig`, or the command line names a denied path. The audit log may only be read by read-only programs without `>`.
- Writing `/etc/jarvis/permissions.conf` is allowed, but the daemon re-reads it and restores the previous file when the result has no valid server.
- Limit: with `/bin/sh` on the device the command check is best effort (scripts are not inspected). The real boundary is TLS + pairing + emergency stop + audit log.

## Dev rights of the Boss's own devices (Dell, HP)
- `assets/jarvis/permissions-dell-dev.conf` and `permissions-hp-dev.conf` (identical) carry `devmode = yes`, `screenshot = always`, `input = yes`, `sysinfo = yes`, `command_allowed = /bin/sh`, `read = /`, `write = /`, `list = /`. The shipped default `permissions.conf` and `permissions-hp.conf` stay locked down; public images refuse these keys.
- `tools/ota/publish-dev.sh` ships this dev config as `/etc/jarvis/permissions.conf` in the dev feed (only the Boss's devices use that feed).
- With dev mode ACTIVE a double quote groups words: `/bin/sh -c "ota system status"` reaches sh as three arguments. Without dev mode quotes are not special.
- After the emergency stop (`jarvisctl dev off`) the plain lists apply again, and they now also say `read = /` / `write = /`: the stop file protects the device only together with removing the dev config from the device.

## Turn on
- Ship the dev config: `HP_DEV=1 tools/ota/republish-hp.sh "<notes>"` (copies `assets/jarvis/permissions-hp-dev.conf` = HP config + `devmode = yes`, `screenshot = always`, `input = yes`).
- Update the device: `/bin/ota system apply restart`, then `jarvisctl dev` (must say `Dev mode: ACTIVE` after the next job).
- Public images refuse `devmode = yes` / `screenshot = always` (`tools/usbimg/build.sh`).

## Turn off / emergency stop
- At the device or through the bridge: `jarvisctl dev off` (creates `/var/jarvis/dev-off`, the very next job is refused).
- `jarvisctl dev on` releases the stop only at the device; a process started by the bridge is refused.
- Permanently: publish without `HP_DEV` (the HP config has no `devmode`).
- `jarvisctl dev` / `jarvisctl status` show the state.

## Gates
- `tools/hpconf/run.sh` (config rules incl. counter-proofs), `tools/bridge2/devmode.sh` (VM: deny list, counter-proof without devmode, emergency stop, stop marker at boot, stale marker after 60 s, marker from an earlier boot, heartbeat during 100 s of long commands).
