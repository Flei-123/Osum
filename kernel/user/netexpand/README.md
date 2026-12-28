# kernel/user/netexpand

What joining a Wi-Fi network needs besides a password, shared by the quick settings (`qspanel/qpwform.fi`) and Settings > Wi-Fi
(`settings/setwifiexp.fi`). No looks in here, the caller builds the form.

- `nxenterprise.fi`: the 802.1X login (method, user name, anonymous identity, server certificate: remember / system store / do not
  check): names and choice for the caller's form, `event` for its keys, `submit` stores the login in `wlanprofstore` (so "connect
  automatically" works) and starts `wlanctl connect --eap` (`kernel/user/wlaneapjoin.fi`).
- `nxfail.fi`: why the last attempt failed, in words, and the question about an unknown server certificate.

Gates: `qsnetwifi`, `qsnetlist`, `settingswifi`, `eaptile` (enterprise login in QEMU).
