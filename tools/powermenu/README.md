# tools/powermenu

Gate: the start menu power popup stands on the power button (right edges within 2 px, bottom above the
button top) at UI scale 1, 1.5 and 2. Reads the `launcher: power open mx= .. bw=` report of
`kernel/user/launcher.fi` (`say_power_geometry`).

Run: `/root/jarvis/bin/heavy bash tools/powermenu/run.sh`. Anchor logic: `fuiscene.menu_open_above`.
