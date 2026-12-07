# kernel/user/settings

Pages and layout of the Settings app (`/bin/settings`, entry point `kernel/user/settings.fi`).

- `setbuild.fi` builds the scene: search row, side navigation, header, card columns, scrolling pane.
- `settok.fi` is the bridge to the Firn fUi design system: spacing, radius and type tokens come from
  `fui.ds_tokens_prim` / `fui.ds_tokens_type` of the pinned Firn toolchain (`firn.toolchain`), nothing is copied.
  Layout code asks for a token (`settok.space(SP_L)`), never for a literal pixel count.
  `base_*` return unscaled pixels for scene nodes, the other accessors apply the window scale for canvas drawing.
- `setids.fi` holds the widget ids (gate `tools/setids`), `setpages.fi` and `set*.fi` the page contents.
- Panes (`fuiscene.pane_open`) always fill the space the parent leaves over; do not compute heights by hand.

Gates: `tools/settingsman`, `tools/settingsfit`, `tools/settingstp`, `tools/setids`, `tools/bt/settings.sh`,
`tools/look`, `tools/design`, `tools/midline`.
