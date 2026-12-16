# kernel/user/netexpand

Body of the expanding Wi-Fi network tile, shared by the Quick Settings flyout (`qsnet/qsnpanel`) and Settings > Wi-Fi (`settings/setwifiexp`).

- `netexpand.fi`: password / saved / connected bodies and the shared pieces (action row, "connect automatically" check, message line). Hosts register their widget keys once with `set_key`; Enter = SLOT_CONNECT, Esc = SLOT_CANCEL.
- `nxenterprise.fi`: 802.1X fields (method PEAP/TTLS, user name, anonymous identity, server certificate: remember / system store / do not check). `submit` stores the login in `wlanprofstore` (so "connect automatically" works) and starts `wlanctl connect --eap` (`kernel/user/wlaneapjoin.fi`).

Gates: `qsnet`, `qsnetwifi`, `qsnetlist`, `settingswifi`, `eaptile` (enterprise tile in QEMU).
