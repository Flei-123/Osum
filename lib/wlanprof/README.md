# lib/wlanprof

Saved Wi-Fi profiles (`/etc/wlan.profiles`, mode 0600, written by `kernel/user/wlanprofstore.fi`).

- `profiles.fi` — the table (16 rows): `P` lines = passphrase profile, `E` lines = enterprise profile, `H` = hold line; parse/render, find/put/put_eap/remove.
- `eaprec.fi` — the 802.1X part of a row: method (PEAP/TTLS), server certificate policy (remember / system store / do not check), user name, anonymous identity, password.
- `scanline.fi` — one scan result line (SSID up to the last ` ch=`, RSSI).
- `autopick.fi` — auto-connect decision over a `/proc/wlan` snapshot: link state from the `auto=` line, strongest visible saved network with auto-connect (the configured network leads by 10 dB so twin SSIDs of one site do not swap), skip of a failing configured network, re-join after `rc=-102` (network not seen).

Callers: `wlanprofstore`, `netdwlan` (auto-connect, run by `netd` every 10 s whenever the Wi-Fi link is down, whatever other uplinks exist), the Wi-Fi tiles. Tests: gate `wlanprof` (`tools/wlanprof`, host), `eaptile` (QEMU).
