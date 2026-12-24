# lib/eap — 802.1X / EAP (WPA2-Enterprise) peer

Purpose: the pieces a supplicant needs to join school/company Wi-Fi (PEAPv0/MSCHAPv2, TTLS/PAP or TTLS/MSCHAPv2).

- `mschapv2.fi` — MS-CHAPv2 peer math (RFC 2759) + MPPE keys / plain EAP-MSCHAPv2 MSK (RFC 3079).
  Uses `lib/crypto/md4.fi`, `sha1.fi`, `des.fi`. Inside PEAP/TTLS the PMK comes from the TLS keying
  material, not from these keys.
- `packet.fi` — EAP header parse (length checked against buffer and code) + Identity/Nak/typed responses.
- `mschapv2msg.fi` — EAP-MSCHAPv2 type data: Challenge parse, Response build, Success "S=" check
  (constant time; rejects a server that does not know the password), Failure E= code, ack.
- `tlsframe.fi` — PEAP/TTLS framing (L/M/S flags, version bits): fragment reassembly and output
  fragmentation (`FRAGMENT_MAX`).
- `peap.fi` — PEAPv0 phase 2: compressed inner EAP (Identity, MSCHAPv2) and the closing Result TLV.
  Crypto binding is not sent (optional in hostapd, unknown to FreeRADIUS).
- `ttls.fi` — TTLSv0 phase 2 PAP: User-Name / User-Password AVPs.
- `ttlschap.fi` — TTLSv0 phase 2 MSCHAPv2 (RFC 5281 11.2.4): User-Name + MS-CHAP-Challenge + MS-CHAP2-Response AVPs (challenge derived from the TLS PRF "ttls challenge"), verifies the server's MS-CHAP2-Success "S=" (server proof). Chosen with `inner mschapv2` in /etc/wlan.eap (`peer_set_ttls_chap`).
- `peer.fi` — the state machine (`peer_receive` per EAP packet): Identity (anonymous outer identity),
  Nak to the configured method, TLS 1.2 over `lib/tls/memio.fi`, MSK = TLS PRF "client EAP
  encryption" (PEAP) / "ttls keying material" (TTLS), PMK = MSK[0..32]. EAP-Success counts only after
  a finished tunnel. Server certificate: CA store + name, or "do not validate" (verdict recorded); optional
  pin (`peer_set_pin`) checked right after the handshake, before user name or password leave (FAIL_UNTRUSTED).
- `trace.fi` — one text line per EAP packet for diagnosis, free of names and secrets (written by
  `kernel/app/eapd/eaptrace.fi`).
- `certpin.fi` — server certificate pin = SHA-256 of the leaf DER (`tls_peer_leaf`), 64-hex text form for
  `/etc/wlan.eap` (`pin`) and `/run/eapd.status` (`server=`).
- `certreason.fi` / `certinfo.fi` — x509 verdict -> `wlanfail.reason`; subject/issuer/validity for the trust dialog.
- Method `METHOD_AUTO` (`peer_new(0)`): adopt the first PEAP/TTLS request, Nak the rest with both types (`packet.build_nak_list`);
  `peer_set_ask_unknown`: with neither CA nor pin stop after the handshake (reason cert-unknown), credentials stay home.
- `eapol.fi` — EAPOL header (version 2; types EAP-Packet / Start / Logoff / Key): `build`, length-checked `parse`.
- Joined to the radio by `lib/wlan/join_eap.fi`: after association the join loop feeds every EAPOL type-0
  frame to a hook (`join_eap_set`), sends its answer back as EAPOL, and takes the PMK from the hook on
  EAP-Success; then the normal 4-way handshake runs with AKM 1 (802.1X). `wlan.conf` knows the profile line
  `eap <method>` (no passphrase, no PBKDF2).
- Hook implementation: `kernel/net/wlan_eaprelay.fi` (kernel mailbox, syscalls in `kernel/sys/syseap.fi`) +
  the user-space daemon `kernel/app/eapd.fi` (in the image, started by init); CLI `wlanctl connect SSID --eap ...`
  (`kernel/user/wlanctl_eap.fi`). Not here yet: connect dialog (fUi), credential storage in vaultd,
  TLS 1.3 EAP (RFC 9427), EAP-TLS with client certificate.

Callers: `lib/wlan/join_eap.fi` (hook set by `kernel/net/wlan_auto.fi` for profiles with an `eap` line), `kernel/app/eapd.fi`.
Gate: `tools/eap/run.sh` (gate `eap`, host-only, ~35 s; model `tools/eap/msg_check.py`, MD4 reference
`tools/eap/nthash_ref.py`; `tools/eap/conf_gate.sh` checks eapd's `/etc/wlan.eap` parser and pin append;
`tools/eap/peer_gate.sh` runs the peer against hostapd's EAP server through
`tools/eap/radius_relay.py` and compares the MSK with the MS-MPPE keys hostapd hands to the AP).
