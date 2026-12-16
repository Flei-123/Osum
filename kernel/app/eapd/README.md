# kernel/app/eapd

Modules of the 802.1X supplicant daemon `/bin/eapd` (entry point `kernel/app/eapd.fi`).

- `eapconf.fi` — reads `/etc/wlan.eap` (root only, written by `wlanctl connect SSID --eap ...`):
  `method peap|ttls`, `identity`, `password`, `anonymous`, `ca` (PEM path; present = server certificate is
  validated), `domain` (server name), `pin` (SHA-256 of the server certificate). `creds_add_pin` appends the pin.
- `eapstatus.fi` — writes `/run/eapd.status`.

Flow: the kernel join (`lib/wlan/join_eap.fi`) calls the hook `kernel/net/wlan_eaprelay.fi`, which parks the
EAP request; eapd polls `SYS_OSUM_EAPGET` (1323), runs `lib/eap/peer.fi` and answers with `SYS_OSUM_EAPPUT`
(1324, `kernel/sys/syseap.fi`). On Request/Identity the credentials are re-read and a fresh peer starts.
Result for the UI: `/run/eapd.status` (`ok`, `failed password|tls|server|untrusted|protocol|rejected|credentials`,
plus ` server=<64 hex>` once the server showed its certificate).
Trust on first use (Windows default without a CA): with neither `ca` nor `pin`, the first successful login
appends `pin <hex>`; from then on a different server certificate ends the login before credentials are sent.
Image: `tools/usbimg/build.sh` (APPS + inittab `eapd:*:respawn:/bin/eapd`).

Tests: gate `eap` (`tools/eap/run.sh`: `conf_gate.sh` for eapconf + certpin, `peer_gate.sh` for the peer
incl. pin against hostapd). Relay + eapd end-to-end in QEMU is not gated yet.
