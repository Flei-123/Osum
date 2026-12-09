# kernel/user/qsnet

Quick-settings network panel. `kernel/user/qsnet.fi` keeps the export block and one-line wrappers.

- `qsnbase`: shared statics.
- `qsnstate`: network state helpers (SSID, link kind, text, poll watch).
- `qsnbuild`: row/footer/header builders and reveal animation.
- `qsnpanel`: list, password and saved-network panels, `poll`.
- `qsntrace`: trace boxes for the gate witness.

Siblings `qsnetplan`, `qsnetdraw`, `qsnetfake` stay in `kernel/user/`. Gates: `qsnet`, `settingswifi`, `rowscroll`.
