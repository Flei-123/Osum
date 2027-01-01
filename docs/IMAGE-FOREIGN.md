# No foreign command line programs on the system image (r162)

Decision of 31.12.2026. Enforced by `tools/usbimg/foreign_check.py` in every image build, gate `tools/imageforeign`.

## What left the image

| Program | Was on the image when | Now |
|---|---|---|
| BusyBox (`/bin/busybox`, `/bin/sh`) + musl loader | test image (`BBSH=1`) | `/bin/sh` is `kernel/user/sh.fi`; the loader comes with Store `linuxrt` |
| curl | dev sticks (`STONES`, `HP_DEVBIN`) | own `/bin/fetch` (HTTPS, POST, `-o`) |
| git + https helpers | dev sticks | Store `dev-git` |
| python3 + stdlib | dev sticks | Store `dev-python` |
| make | dev sticks | Store `dev-c` |
| tcc + headers | dev sticks | Store `dev-c` (gcc; tcc itself is in no package) |
| strace | dev sticks | in no Store package yet (add `seed strace` to `dev-c` with the next lock) |
| lua, sqlite3 | only with `LUA=` / `SQLITE=` | not offered |

## Who used BusyBox applets

| User | Applets | Own program | Missing there | Today |
|---|---|---|---|---|
| image start files (`inittab`, boot words) | `sh` | `sh` | - | own shell |
| kernel, terminal window | `sh` (`/bin/osh` side path) | `sh` | - | side path removed |
| programs calling `system()` / `popen()`, `#!/bin/sh` starters (LibreOffice `soffice`, Debian wrappers) | `sh -c`, scripts | `sh` | signal traps, aliases, `echo` escapes | own shell |
| Store Wine, `winerun` | `sh cat cp grep sleep stat` | `sh cat cp grep sleep` | `cp -dR`, `grep -a -E`, `stat` (no program) | BusyBox inside the Wine package |
| Store `foot` (`SHELL`) | `sh` | `sh` | - | `/bin/sh` |
| gates (`tools/{abimatrix,devtools,dynlader,linuxapps,mesa,unterbau,x11,xremote,vscodium,...}`) | many | - | - | test rigs with their own BusyBox, not part of the system |

## Options own programs lack that scripts commonly use

- `grep`: substring match only; `-v -c -q`, no `-E -i -a -e`, no regular expressions.
- `cp`: no `-r -R -d -a`.
- `stat`, `readlink`, `awk`, `expr`: no program.

## Shell gaps

`trap` runs the EXIT action and ignores or resets signals, but does not catch them; no aliases; no `echo` builtin, so
`/bin/echo` prints escapes literally where Debian's `dash` would translate them.
