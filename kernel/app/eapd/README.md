# kernel/app/eapd

Modules of the 802.1X supplicant daemon `/bin/eapd` (entry point `kernel/app/eapd.fi`).

- `eapconf.fi` — reads `/etc/wlan.eap` (root only, written by `wlanctl connect SSID --eap ...`):
  `method peap|ttls`, `identity`, `password`, `anonymous`, `ca` (PEM path; present = server certificate is
  validated), `domain` (server name), `pin` (SHA-256 of the server certificate). `creds_add_pin` appends the pin.
- `eapstatus.fi` — writes `/run/eapd.status`.
- `eaptrace.fi` — packet trace of the current attempt (`/run/eap.trace`) and of the last failed one
  (`/var/log/eap-failed.trace`), with time and SSID; never names, passwords or keys (format: `lib/eap/trace.fi`).

Flow: the kernel join (`lib/wlan/join_eap.fi`) calls the hook `kernel/net/wlan_eaprelay.fi`, which parks the
EAP request; eapd polls `SYS_OSUM_EAPGET` (1323), runs `lib/eap/peer.fi` and answers with `SYS_OSUM_EAPPUT`
(1324, `kernel/sys/syseap.fi`). On Request/Identity the credentials are re-read and a fresh peer starts.
Result for the UI: `/run/eapd.status` (`ok`, `failed <wlanfail reason token>` or `failed credentials`; detail lines `subject=`, `issuer=`, `valid=`, `method=`, `offered=`; see docs/WLAN-ENTERPRISE.md;
plus ` server=<64 hex>` once the server showed its certificate).
First contact (neither `ca` nor `pin`): the handshake runs, the login is held back and the certificate is reported (reason
`cert-unknown`, fingerprint in `server=`); the dialog pins it per SSID and reconnects with a `pin` line. `trust first` keeps
the silent trust on first use (the first successful login appends `pin <hex>`). Afterwards a different server certificate ends
the login before credentials are sent (`cert-pin-mismatch`).

Tests: gate `eap` (`tools/eap/run.sh`: `conf_gate.sh` for eapconf + certpin, `peer_gate.sh` for the peer
incl. pin against hostapd). Relay + eapd end-to-end in QEMU is not gated yet.
