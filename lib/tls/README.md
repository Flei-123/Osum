# lib/tls — TLS 1.3/1.2 client, X.509, root store

- `tls.fi` — the client (record layer, handshake state machine, blocking and non-blocking mode).
  Callers: lib/mail, lib/fv, lib/netdiag, kernel/app (jmlink, knetz).
- `memio.fi` — the same client without a socket (EAP-PEAP/TTLS carry records in EAP packets):
  `tls_init_mem`, `tls_feed`, `tls_take_out`, keying-material export `tls_export_keying` (TLS 1.2).
  Caller: lib/eap/peer.fi.
- `x509.fi`, `der.fi`, `roots.fi` — certificates, chain verification, trusted roots.
- `keys.fi` (TLS 1.3 key schedule), `prf12.fi` (TLS 1.2 PRF), `clockgate.fi` (trusted time).
- `*_main.fi` — host tools used by the gates.

Gates: `tls12`, `tls13rekey`, `roots`, `mail`; memio + export via `eap` (tools/eap/peer_gate.sh).
