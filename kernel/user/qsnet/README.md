# kernel/user/qsnet

Quick-settings network panel. `kernel/user/qsnet.fi` keeps the export block and one-line wrappers.

- `qsnbase`: shared statics.
- `qsnstatus`: network state helpers (SSID, link kind, status text, poll watch, report lines).
- `qsnlink`: link/row helpers (wired state, row text, text fitting, back/open page).
- `qsnbuild`: row/footer/header builders and reveal animation.
- `qsnpanel`: list, password and saved-network panels, `poll`.
- `qsntrace`: trace boxes for the gate witness.

Siblings `qsnetplan`, `qsnetdraw`, `qsnetfake` stay in `kernel/user/`. Gates: `qsnet`, `settingswifi`, `rowscroll`.
