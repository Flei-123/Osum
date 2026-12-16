# kernel/user/qsnet

Quick-settings network panel. `kernel/user/qsnet.fi` keeps the export block and one-line wrappers.

- `qsnbase`: shared statics.
- `qsnstbase`: `netget` field offsets and state constants.
- `qsnlink`: link state helpers (SSID, link kind, report lines, poll watch).
- `qsnrow`: row text, current-row lookup and Wi-Fi enabled checks.
- `qsnbuildbase`: shared builder state.
- `qsnrows`, `qsnfoot`: row builders and footer/header builders with the reveal animation.
- `qsnpanel`: list, password and saved-network panels, `poll`.
- `qsntrace`: trace boxes for the gate witness.

Siblings `qsnetplan`, `qsnetdraw`, `qsnetfake` stay in `kernel/user/`. Gates: `qsnet`, `qsnetwifi`, `qsnetlist` (scales 1, 150 %, 2), `settingswifi`, `rowscroll`.

Rules: rows, the current-network tile and the switch are `flat_tile`s that paint everything themselves, so they get no widget label (it showed through the hover plate and drew every name twice). The list pane is sized in device pixels via `fuiscene.pane_open_sized`.

Look (Windows 11 flyout): signal = `WIFI_n` arc glyph (dim full fan under the lit level) with a small lock badge for secured networks (`qsnetdraw.paint_signal`); back and refresh are flat icon buttons; rows paint a plate only on hover, press or selection; Disconnect / Connect / Forget / Next / Cancel are compact buttons right-aligned in `qsnfoot.action_row`.
