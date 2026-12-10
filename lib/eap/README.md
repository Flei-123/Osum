# lib/eap — 802.1X / EAP (WPA2-Enterprise) peer

Purpose: the pieces a supplicant needs to join school/company Wi-Fi (PEAPv0/MSCHAPv2, TTLS/PAP).

- `mschapv2.fi` — MS-CHAPv2 peer math (RFC 2759) + MPPE keys / plain EAP-MSCHAPv2 MSK (RFC 3079).
  Uses `lib/crypto/md4.fi`, `sha1.fi`, `des.fi`. Inside PEAP/TTLS the PMK comes from the TLS keying
  material, not from these keys.
- Not here yet: EAP state machine, PEAP/TTLS tunnel over `lib/tls`, credential storage.

Callers: none yet (scan classification `beacon.SELF_ENTERPRISE` blocks PSK attempts meanwhile).
Gate: `tools/eap/run.sh` (gate `eap`, host-only, seconds).
