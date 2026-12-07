# kernel/user/fuiscene

Ring-3 retained UI scene wrapper over Firn `fui.scene`, `fui.viewport`, and `plat.fuiwirt`.

- `fsrun.fi` event pump, layout/paint lifecycle, discrete wheel handling (`host_set_overscroll(true)`), sub-pixel touchpad scroll (`EV_SCROLL_X`/`EV_SCROLL_Y`), and `EV_SCROLL_END` handling.
- `fsctl.fi` scrollable panes (`viewport_set_wheel_overscroll(true)`, `pane_scroll` via `viewport_drag`, immediate `pane_scroll_end` spring release), dialogs, and editor hooks.
- `fscore.fi`, `fsbase.fi`, `fsdraw.fi`, `fsedit.fi`, `fsfield.fi`, `fsfit.fi`, `fsfocus.fi`, `fsimage.fi`, `fslang.fi`, `fspop.fi`, `fstile.fi`, `fstoggle.fi` supporting scene/widget modules.
- Entry point: `kernel/user/fuiscene.fi`.
- Gates: `tools/overscroll`, `tools/fuisurface`, `tools/a11y/scene.sh`.
