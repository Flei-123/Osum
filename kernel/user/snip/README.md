# kernel/user/snip — the snipping tool (/bin/snip)

Entry: `kernel/user/snip.fi` -> `snipapp.run`. Callers: taskbar (Print, Win+Shift+S) and jarvismini,
both through `sniplaunch.fi`; the app bundle `assets/apps/snip.osp`; the shell. User doc: `docs/SNIP.md`.

| Module | Task |
|---|---|
| `snipapp` | command line -> capture -> save, or one of the windows |
| `snipargs` | the command line |
| `snipcap` | the only capture: `/dev/fb` into an XRGB picture, crop |
| `snipwins` | window rectangles from the window server |
| `snipfile` | the only way out: PNG, clipboard, notification |
| `snippath` | screenshot file names (also used by jarvismini) |
| `sniplaunch` | how other programs start the tool |
| `snipover` | full-screen picker |
| `snipedit`, `snippix` | editor window and its drawing operations |
| `sniplog` | serial log lines the gate reads |

Rules: capture, save and launch each have exactly one place (`tools/snip/rules.sh` enforces it).
Gate: `tools/snip/run.sh`.
