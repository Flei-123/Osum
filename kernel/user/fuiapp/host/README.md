# fuiapp/host -- immediate host of the fUi app runtime

Window table, widget table (`window/`), layout, event routing and the accessibility tree behind `kernel/user/fuiapp.fi`.
Only the canvas widget (`K_CANVAS`) is created by programs today: the scene API (`fuiscene`, `fuied`) paints into that
canvas and owns every scrollable list, table and text area. The host forwards wheel and touchpad events to the canvas
unchanged (`hdraw.on_wheel/on_scroll/on_scroll_end`, sub-pixel units, `SCROLL_END`), so all scrolling is pixel scrolling on
`lib/fui/rowscroll.fi` / `fui.viewport` in `fuiscene/fsctpix` + `fsedpix`. The host has no row-based scroll code of its own
(its list/table widgets, which had no constructor caller, were deleted in r1327; the button/check/entry/tabs/menubar/tile/card/choice kinds, the menu/dialog window nodes and every function only they used followed in r1328 -- add a widget kind only together with a constructor).

| path | what |
|---|---|
| `hbase.fi`, `hcontrol.fi`, `hdrop.fi`, `htheme.fi`, `hdraw.fi` | constants and shared state, drop target, theme poll, slider painter and wheel forwarding |
| `window/` | widget accessors (`hwcore`), dirty rects + blink (`hwdirty`), canvas ring + graph (`hwring`), control / image metrics (`hwmetric`), window begin + background (`hwpaint`), text + `say_*` (`hwtext`) |
| `layout/` | text helpers + focus ring (`hltext`), widget creation + relayout (`hlplace`), separators (`hlsep`), images + `only_decoration` (`hlcard`), hit test + animation (`hlhit`) |
| `hevent.fi` + `event/` | mouse down (`hevdown`), keys (`hevkey`), windows + frame painting (`hevwin`) |
| `axtree/` | pointer moves + drop (`haxmove`), tree nodes (`haxnode`), the per-frame pump (`haxrun`) |

Callers: `kernel/user/fuiapp.fi`, `fuiscene/*`. Gates: `rowscroll`, `overscroll`, `hostscroll`, `hidwheel`, `touchgest`, `a11y`, `layers`.
Names are global by last path segment: every module here has a unique prefix (`hw*`, `hl*`, `hev*`, `hax*`).
