# tools/wlanfail

Host gate `wlanfail` (`run.sh`, seconds, no QEMU): token table, join-result / MSCHAPv2 / x509 mappings,
the "wrong password only on evidence" rule and the `/proc/wlan` (failure reason, `conn` line) + `/run/eapd.status` readers, against
`oracle.fi`; 10 controls (a broken library copy must turn a check red). The EAP side (auto method,
trust-on-first-use, Nak, cert verdicts) is gated by `tools/eap/peer_gate.sh` against hostapd and scripted fake servers.
