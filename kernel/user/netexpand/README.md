# kernel/user/netexpand

Body of the expanding Wi-Fi network tile, shared by the Quick Settings flyout (`qsnet/qsnpanel`) and Settings > Wi-Fi (`settings/setwifiexp`).

- `netexpand.fi`: password / saved / connected bodies and the shared pieces (action row, "connect automatically" check, message line). Hosts register their widget keys once with `set_key`; Enter = SLOT_CONNECT, Esc = SLOT_CANCEL.
- `nxenterprise.fi`: extension point for 802.1X fields (user name, EAP method). Empty on purpose.

Gates: `qsnet`, `qsnetwifi`, `qsnetlist`, `settingswifi`.
