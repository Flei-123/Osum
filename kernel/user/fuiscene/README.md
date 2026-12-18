# kernel/user/fuiscene

Ring-3 retained UI scene wrapper over Firn `fui.scene`, `fui.viewport`, and `plat.fuiwirt`.

- `fsrun.fi` event pump, layout/paint lifecycle, discrete wheel handling (`host_set_overscroll(false)`: wheel notches never bounce), sub-pixel touchpad scroll (`EV_SCROLL_X`/`EV_SCROLL_Y`), and `EV_SCROLL_END` handling.
- `fswin.fi` window open/close and `pump_all`/`pump_win` (window table `fsrunbase.w_n`).
- `fsctl.fi` scrollable panes (`viewport_set_wheel_overscroll(true)`, `pane_scroll` via `viewport_drag`, immediate `pane_scroll_end` spring release), dialogs, and editor hooks.
- `fsdlgtext.fi` how many lines a message dialog needs for its text (wraps at word boundaries, up to 4 lines) and the extra height `fsctl.dlg_h` adds.
- `fsctpix.fi` pixel scrolling for table (ct) slots: one `fui.viewport` per slot through `lib/fui/rowscroll.fi`; `s_ct_top` is only a cache of its first row. Draw, hit test, wheel, touchpad and SCROLL_END all go through it.
- `fsedpix.fi` the same for the multi-line text areas (`fuied`): one viewport per editor slot; it publishes the first line (`TS_TOP`) and the pixel offset of that line (`TS_ORG`), which `ed_paint` and `ed_hit` read.
- Panes (`fsctl.pane_*`) also carry the Wi-Fi list (`qsnet.fi`, windowed by `lib/fui/unitwin.fi`) and the virtual list `rowlist.fi`: they build only the units that intersect the view and stand in spacers for the rest; `pane_offset_pt` / `pane_ensure_pt` / `pane_scroll_to_pt` work in design points.
- `fssize.fi` control sizing: `button_fit`/`button_size` (width = label + padding, min_w is only a floor, two lines only when the card itself is too narrow), `fill_row` (field takes the free row width, min_w makes a `row_wrap` row move the next controls below).
- `fsbarnode.fi` (nodes of a painted bar: frame, `bar_item`, overlay, one registered hook `(key, plate state)`, `key_state`), `fscore.fi`, `fsbase.fi`, `fsdraw.fi`, `fsedit.fi`, `fsfield.fi`, `fsfit.fi`, `fsfocus.fi`, `fsimage.fi`, `fslang.fi`, `fspop.fi` (popup menu paint + keys), `fspopgeo.fi` (popup geometry), `fspoprow.fi` (one row decoded: marks, label, shortcut), `fstile.fi`, `fstoggle.fi` supporting scene/widget modules.
- `fsdefault.fi` default/cancel keys of the current build (`set_default_key`/`set_cancel_key`, cleared on every rebuild): Enter in a single-line entry reports the default key, Esc the cancel key; multi-line fields keep Enter as a line break. Gate: `tools/fuidefault`.
- `fsplate.fi` `window_plate`: the column that fills a frameless window (control panel) and paints the window's rim and fill with the server radius (`uitheme.win_round`), so the client never draws a second arc inside the server's corner cut. Gate: `tools/aacorner` (qs corners + mutant).
- `fsshape.fi` shape contract for custom-painted nodes: `adopt_panel` / `adopt_field` give the node the radius its painter uses (class rule, the cascade rewrites node styles), so the kind's plate/border/focus ring never shows as a second arc at the corners. Gate: `tools/cornerink` (tiles + table pixel check + counter-proof). Call it from every new painter that draws its own plate.
- `fssurface.fi` the ONE painter of an interactive surface: `paint` (body, selected tint + accent rim, hover/pressed wash), `state_layer` (wash only, for nodes that keep the generic body), `state_of` (TS_* bits of a widget), `focus_ring`. Tiles, buttons, links and flat canvases call it instead of drawing their own hover/selected/ring colours, so a state never changes the corner shape. Gate: `tools/surfacestate`.
- Entry point: `kernel/user/fuiscene.fi`.
- Row flavours (`fscore.fi`): `row` centres its children across, `row_stretch` stretches them, `split` pins them to the top edge. A nav list next to a content column MUST be a `split` (a centred row moves the shorter block by half the height difference); gates `tools/uiaudit` (static) and `tools/fuilayout` (`jump` rule on a booted image).
- `fsrulecap.fi` writes `fuiscene: sheet_rule_overflow w<win> rules= dropped= max=` when a build lost style rules (sheet full); read by `tools/qsplate`.
- `fsradtrace.fi` traces the selected table row (screen rect, radius px, theme radii pt) under `/etc/uitrace` for `tools/radscale`.
- Gates: `tools/uiaudit`, `tools/fuilayout`, `tools/overscroll`, `tools/rowscroll`, `tools/fuisurface`, `tools/a11y/scene.sh`, `tools/radscale`.
