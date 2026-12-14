# kernel/app/eapd

Modules of the 802.1X supplicant daemon `/bin/eapd` (entry point `kernel/app/eapd.fi`).

- `eapconf.fi` — reads `/etc/wlan.eap` (root only): `method peap|ttls`, `identity`, `password`,
  `anonymous`, `ca` (PEM path; present = server certificate is validated), `domain` (server name).

Flow: the kernel join (`lib/wlan/join_eap.fi`) calls the hook `kernel/net/wlan_eaprelay.fi`, which parks the
EAP request; eapd polls `SYS_OSUM_EAPGET` (1323), runs `lib/eap/peer.fi` and answers with `SYS_OSUM_EAPPUT`
(1324, `kernel/sys/syseap.fi`). On Request/Identity the credentials are re-read and a fresh peer starts.
Result for the UI: `/run/eapd.status` (`ok`, `failed password|tls|server|protocol|rejected|credentials`).

Tests: compile only so far (`firnc --profile=app -c kernel/app/eapd.fi`); peer logic is gated by `eap`
(`tools/eap/run.sh`). Not yet in the image app list or started at boot.
