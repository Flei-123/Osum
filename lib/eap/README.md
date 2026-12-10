# lib/eap — 802.1X / EAP (WPA2-Enterprise) peer

Purpose: the pieces a supplicant needs to join school/company Wi-Fi (PEAPv0/MSCHAPv2, TTLS/PAP).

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
- `peer.fi` — the state machine (`peer_receive` per EAP packet): Identity (anonymous outer identity),
  Nak to the configured method, TLS 1.2 over `lib/tls/memio.fi`, MSK = TLS PRF "client EAP
  encryption" (PEAP) / "ttls keying material" (TTLS), PMK = MSK[0..32]. EAP-Success counts only after
  a finished tunnel. Server certificate: CA store + name, or "do not validate" (verdict recorded).
- Not here yet: EAPOL type-0 dispatch in `lib/wlan/link.fi` (PMK into the 4-way handshake), the
  connect dialog (fUi), credential storage (vaultd), TLS 1.3 EAP (RFC 9427).

Callers: none yet (scan classification `beacon.SELF_ENTERPRISE` blocks PSK attempts meanwhile).
Gate: `tools/eap/run.sh` (gate `eap`, host-only, ~35 s; model `tools/eap/msg_check.py`, MD4 reference
`tools/eap/nthash_ref.py`; `tools/eap/peer_gate.sh` runs the peer against hostapd's EAP server through
`tools/eap/radius_relay.py` and compares the MSK with the MS-MPPE keys hostapd hands to the AP).
