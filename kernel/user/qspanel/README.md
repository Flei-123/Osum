# kernel/user/qspanel

The pages of the quick settings panel. `kernel/user/qs.fi` owns the window (open, close, place, poll) and calls `qppages.fi`.
Design: `design/control-center` of the project (mockup), all looks and measures in `panel.fss`, colours from the glass palette of
`fuiscene/page` (`dark.fss`, `light.fss`).

- `qpbase` keys, page number, list pane; `qppages` which page is built and what a click leads to (stay, draw again, close)
- `qpmain` main page: `qptiles` (which switches this machine has, state, click), `qplevels` (brightness, volume)
- `qpwifi` + `qpwform` networks and the form of the opened one (state: `qsnet/`), `qpbt` Bluetooth (`btui/`), `qpsound` volume per
  program (`qsmix.fi`), `qpoff` lock / sleep / restart / shut down (`powercmd.fi`) and the energy modes
- `qpparts` heading, row, foot, live signs; `qpsigns` the drawn signs
- `qpfit` height of the page; a list longer than the screen scrolls
- `qptrace`, `qpreport` the `qs:` lines for the gates, only with `/etc/uitrace`

A new page: constant in `qpbase`, build and act in `qppages`, boxes in `qpreport`.
Look at it without booting: `tools/panelpreview`. Gates: `panelpreview`, `qsfui`, `qsnet*`, `qsmix`, `qsmedia`, `qsbattery`.
