# tbopacity

Pixel gate for the task bar opacity (`run.sh`): four boots of the stick machine with `taskbar_clear` / `taskbar_alpha` in
`/etc/theme.conf` (100 / 50 / 0 % clear, plus the old glass bar at 0 % as counter-proof). `measure.py` returns the colour
distance between an empty bar strip and the desktop strip above it; the gate checks 100 % visible, 0 % see-through,
50 % in between, glass still visible.

Code under test: `kernel/ui/wm` (`FM_TB_CLEAR`, `blur_will`), `kernel/user/uitheme` (`usr_tbclear`, `fx_alpha_tb`),
`kernel/user/taskbar/{paint/tbpframe,tbshadow,tbbarpass}.fi`, switch in `kernel/user/settings/setthemesave.fi`.
