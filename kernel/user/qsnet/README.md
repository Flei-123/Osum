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

Siblings `qsnetplan`, `qsnetdraw`, `qsnetfake` stay in `kernel/user/`. Gates: `qsnet`, `settingswifi`, `rowscroll`.
