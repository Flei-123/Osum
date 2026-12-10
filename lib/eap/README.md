# lib/eap — 802.1X / EAP (WPA2-Enterprise) peer

Purpose: the pieces a supplicant needs to join school/company Wi-Fi (PEAPv0/MSCHAPv2, TTLS/PAP).

- `mschapv2.fi` — MS-CHAPv2 peer math (RFC 2759) + MPPE keys / plain EAP-MSCHAPv2 MSK (RFC 3079).
  Uses `lib/crypto/md4.fi`, `sha1.fi`, `des.fi`. Inside PEAP/TTLS the PMK comes from the TLS keying
  material, not from these keys.
- `packet.fi` — EAP header parse (length checked against buffer and code) + Identity/Nak/typed responses.
- `mschapv2msg.fi` — EAP-MSCHAPv2 type data: Challenge parse, Response build, Success "S=" check
  (constant time; rejects a server that does not know the password), Failure E= code, ack.
- Not here yet: EAP state machine (method selection, PEAP/TTLS tunnel over `lib/tls`, TLS keying
  material -> MSK -> PMK), EAPOL type-0 dispatch in `lib/wlan/link.fi`, credential storage.

Callers: none yet (scan classification `beacon.SELF_ENTERPRISE` blocks PSK attempts meanwhile).
Gate: `tools/eap/run.sh` (gate `eap`, host-only, seconds; model `tools/eap/msg_check.py`, MD4 reference
`tools/eap/nthash_ref.py`).
