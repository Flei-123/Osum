# deskicons

Modules of `/bin/deskicons` (`kernel/user/deskicons.fi`): the icon layer of the desktop, a full-screen `L_DESK` window
started by `desktop.fi`. The window is see-through (`fuiapp.see_through`): it paints only the icons, and the window
server lays them over the desktop window, so wallpaper, live wallpaper and desktop widgets are the desktop's own.
It must never paint a background.

Gates: `tools/deskicons/run.sh`, `tools/settingslive/run.sh`.
