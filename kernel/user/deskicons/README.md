# deskicons

Modules of `/bin/deskicons` (`kernel/user/deskicons.fi`): the icon layer of the desktop, a full-screen `L_DESK` window
started by `desktop.fi`. Because it covers the desktop window it repaints the desktop's wallpaper itself (`diwall.fi`,
same loader and painter as the desktop: `uikit/deskwall` + `uikit/uiwallpaper`).

Gate: `tools/deskicons/run.sh`.
