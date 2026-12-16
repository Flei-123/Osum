# lib/wlanprof

Saved Wi-Fi profiles (`/etc/wlan.profiles`, mode 0600, written by `kernel/user/wlanprofstore.fi`).

- `profiles.fi` — the table (16 rows): `P` lines = passphrase profile, `E` lines = enterprise profile, `H` = hold line; parse/render, find/put/put_eap/remove.
- `eaprec.fi` — the 802.1X part of a row: method (PEAP/TTLS), server certificate policy (remember / system store / do not check), user name, anonymous identity, password.
- `scanline.fi` — one scan result line.

Callers: `wlanprofstore`, `netdwlan` (auto-connect), the Wi-Fi tiles. Tests: gate `wlanprof` (`tools/wlanprof`, host), `eaptile` (QEMU).
