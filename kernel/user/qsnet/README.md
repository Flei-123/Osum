# kernel/user/qsnet

State and actions of the Wi-Fi page of the quick settings. The page itself is `qspanel/qpwifi.fi` and `qspanel/qpwform.fi`; the
panel talks to `kernel/user/qsnet.fi` only.

- `qsnbase`, `qsnstbase`: keys of the controls, message kinds, shared state, words.
- `qsnlink`: adapter, link and SSID, list refresh, signature that tells the panel to draw again.
- `qsnrow`: words of a row and of the page, the network in use, Wi-Fi on or off.
- `qsnpick`: what the controls do (open, join, forget, leave) and `poll`.
- `qsnjoin`: watches a running join; a new network that fails is not kept.
- `qsntrace`: keys to actions, box report for the gates.

`kernel/user/qsnetfake.fi` makes up networks for the gates. Gates: `qsnet`, `qsnetwifi`, `qsnetlist` (scales 1, 150 %, 2), `eaptile`.
