# taskbar

Ring-3 task bar program (`kernel/user/taskbar.fi` is the entry). Window 0 of the scene host.

| files | job |
|---|---|
| `tbbase`, `tbbarbase` | shared state (item tables, geometry, flags) |
| `tblayout`, `tbmetrics`, `tbapps`, `tbtray`, `tbsymbol` | layout, sizes, app/tray tables |
| `tbs{conf,diag,battery,plug,field}`, `tbsbase` | status data: tray fields, clock, battery, plugin text, diagnostics (was `tbstatus`) |
| `tbbandpaint` (+ `paint/`) | band paint loop, `bar_push` into the scene canvas; per-item painters in `paint/` |
| `tbh{paint,step,tip}` | hover plate, pill, dashes, preview and tooltip logic (was `tbhover`) |
| `tbbar{node,click,pump}` | scene nodes (`bar_build`), click / drag handling, per-frame pump (was `tbpaint`) |
| `tbbarpass` | the repaint pass: scene node hook, frame / items / overlay nodes paint into `bar_r`; full or partial (damage span) |
| `tbbarstate` | node state of the items: hover / pressed from the scene node (`hot`, `down`), painted state, damage, `poll` |
| `tbbarcheck` | self-test of the partial pass (`damage_check=1|2` in the taskbar config, read only) |
| `tbshadow` | glyph shadow of the "clear" bar (opacity 0..100 %, Settings > Personalisation > Taskbar); cast after a full pass in `tbbarpass.settle` |
| `tblook`, `tbcompose` | the glass of the islands: tint, rim and blur from the shared page stylesheet (`.dock`, denser `.dock-over` above a maximised window) and the user's transparency choice; the bar window carries per pixel alpha, composed from the retained buffer |
| `tbisland` | the floating islands: band geometry (tighter on screens under 400 pt), island boxes, pane publication to the window server, hit test, flyout anchor |
| `tbshape`, `tbmaxkey` | what the bar does under a maximised window (conf key `maximized=dock\|float\|hide`, missing = dock; shared with Settings): the maximised signal from the window list, the two reserves, the melt into the dock |
| `tbstrut`, `tbhide` | the strut (sent only when it changes) and the quick settings area; the bar leaving, coming back and changing shape |
| `tbcell` | the button cell in both shapes: floating a control inside an island, docked a cell over the whole thickness (hit up to the screen edge, one symbol size, inset highlight); every size in layout and painters comes from here |
| `tbdock` | places the app side of a horizontal bar (centred or left) between the screen edge and the status island |
| `tbappsym` | app symbols and title shortening |
| `tbstartlogo` | start-button mark rendered from SVG at the exact device size, cached (gate `startlogo`) |
| `tbmotion*` | button motion and ghosts |
| `tbpopup`, `tbpreview`, `tbosd`, `tbinput`, `tbjump`, `tblog` | popups, previews, OSD, input, jump lists, tracing |

Right-click menus: `kernel/user/jumplist.fi` (app jump list: Recent / Tasks titles, tasks from the bundle `INFO` `taskN=<label key>|<arg>`, recent entries from `recentfiles` written by explorer and nedit), `kernel/user/trayctx.fi` (menus of the clock and microphone fields; a right click on network, sound or battery opens their control centre page, `qs.page_of_slot`), `taskbar_ctx.fi` (opens them; jump lists open centred over their icon). Gate `ctxwin11`.

Callers: `kernel/ui/kgui/kgsvc.fi` starts the program. Gates: `startlogo`, `win11bar`, `barscene`, `barpop`, `barctx`,
`taskpreview`, `glasslevel`, `tbhover`, `bardamage`, `look`, `desktop`, `taskislands`, `taskfull`, `taskmax`. Design notes: `docs/ui-system.md` section 2c.1.
