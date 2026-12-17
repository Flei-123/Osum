# lib/wlanfail

Purpose: ONE enum for "why did the Wi-Fi connection fail", carried unchanged from the lowest layer to the UI.

- `reason.fi` — `R_*` values, `token`/`from_token` (stable text form), `from_mschapv2` (E=691/648/647/646/649),
  `is_credentials` (the only reasons that may say "wrong password": failed 4-way handshake on a PSK network,
  MSCHAPv2 691), `needs_trust_prompt`. Leaf module, usable from the kernel.
- `view.fi` — reads the reason back from `/proc/wlan` (`fail=<token> status=<802.11 code>`) and
  `/run/eapd.status` (reason token, `server=<sha256 hex>`, `subject=`, `issuer=`, `valid=`, `method=`, `offered=`).

Producers: `lib/wlan/joinreason.fi` (join result -> reason), `lib/eap/peer.fi` (EAP/TLS reasons, `lib/eap/certreason.fi`
for the x509 verdict), `lib/wlan/autojoin.fi` (keeps the last reason), `kernel/fs/procfs/pfsys.fi` (prints it).
The supplicant's reason reaches the join through the EAP mailbox answer code `-16 - reason` (`kernel/sys/syseap.fi`).
Consumers: `kernel/user/netexpand/nxfail.fi` (locale `wlan.fail.<token>` + `.hint`), quick settings `qsnet/qsnrows.fi`.
Gate: `tools/wlanfail/run.sh` (host-only, with controls). Doc: `docs/WLAN-ENTERPRISE.md`.
