# tools/qstray

Gate `qstray`: real clicks on the tray symbols in QEMU. A left click on network, sound or battery opens the main page of the
quick settings and closes it again; a right click opens that symbol's page (battery = energy modes, the same page as the battery
button inside the panel); the battery line names the percentage once (in the symbol) with a clear gap to the words.

- `run.sh [1] [2]`: scale 1 dark discharging, scale 2 light charging. `QSTRAY_OUT=<dir>` keeps pictures and serial log.
- `check.py`: judges the `qs:` report lines and the pictures.

Code under test: `kernel/user/qs.fi`, `kernel/user/qspanel/`, `kernel/user/taskbar/tbbarclick.fi`, `tbbarnode.fi`.
