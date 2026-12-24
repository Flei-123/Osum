# kernel/user/portal

The interfaces of `/bin/portald` (`kernel/user/portald.fi` holds the main loop and the interface registry).

| module | serves | backed by |
|---|---|---|
| `filechooser.fi` (+ `filters.fi`) | portal FileChooser, Request.Close | `/bin/zenity`, i.e. the dialogd picker |
| `notifications.fi` | org.freedesktop.Notifications, portal Notification | the system notification ring |
| `settings.fi` | portal Settings (colour scheme) | `/etc/theme.conf` via `xfxtheme` |
| `openuri.fi` | portal OpenURI | `/etc/handlers.conf` via `handler` |
| `properties.fi` | interface versions | - |

`request.fi` request handles, `uri.fi` file URIs, `child.fi` helper processes, `log.fi` log lines.
Started for Linux apps by `kernel/user/xdgsession.fi`. Gates: `tools/xdgportal/run.sh` (host), `qemu.sh`.
A dialog closes when its caller leaves the bus.
Not served: SaveFiles, multiple selection, OpenURI.OpenFile/OpenDirectory (they pass descriptors),
org.freedesktop.secrets (vaultd gives app callers no secrets; roadmap r2108).
