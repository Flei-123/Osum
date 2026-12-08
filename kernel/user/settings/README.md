# kernel/user/settings

Pages and layout of the Settings app (`/bin/settings`, entry point `kernel/user/settings.fi`).

- `setbuild.fi` builds the scene: search row, side navigation, header, card columns, scrolling pane.
- `settok.fi` is the bridge to the Firn fUi design system: spacing, radius and type tokens come from
  `fui.ds_tokens_prim` / `fui.ds_tokens_type` of the pinned Firn toolchain (`firn.toolchain`), nothing is copied.
  Layout code asks for a token (`settok.space(SP_L)`), never for a literal pixel count.
  `base_*` return unscaled pixels for scene nodes, the other accessors apply the window scale for canvas drawing.
- `setids.fi` holds the widget ids (gate `tools/setids`), `setpages.fi` and `set*.fi` the page contents.
- `setpages.fi` keeps the shared page builders; page state and handlers live in per-topic modules:
  `setnav` (side navigation and search results), `setrects` (hit rectangles), `setbus` (action-bus reports and setters),
  `setmouse` / `settp` (pointer and touchpad), `setpower` (power profiles), `setupd` / `setsysupd` (update channel and system update).
- `settok.gutter()` / `edge_inset()` / `HEADER_H` / `SEARCH_H` / `CONTROL_H` replace the old literal 8/16/28/30/52 px. Cards use SP_L padding;
  fixed-width controls are clamped to the card's inner width (`setdevice.fitw/fitn/first_of` via `setbase.card_room`).
- `setsidefit.fi` owns the side-navigation row heights (window-height dependent) and the shrink-to-fit rule.
- Panes (`fuiscene.pane_open`) always fill the space the parent leaves over; do not compute heights by hand.

Gates: `tools/settingsman`, `tools/settingsfit`, `tools/settingstp`, `tools/setids`, `tools/bt/settings.sh`,
`tools/look`, `tools/design`, `tools/midline`.
