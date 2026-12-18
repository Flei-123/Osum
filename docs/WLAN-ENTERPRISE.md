# WLAN Enterprise (802.1X) and failure reasons

## Failure reasons (one enum)
`lib/wlanfail/reason.fi` is the only list of causes. Flow: join result (`J_*`) or supplicant failure ->
`wlanfail.reason` -> `/proc/wlan` `auto=... fail=<token> [status=<802.11 code>]` -> `kernel/user/netexpand/nxfail.fi`
-> locale `wlan.fail.<token>` (text) + `wlan.fail.<token>.hint` (what to do). For 802.1X the supplicant (`eapd`) hands
its reason to the kernel with the EAP answer code `-16 - reason`, and writes details to `/run/eapd.status`
(`failed <token> server=<sha256>`, `subject=`, `issuer=`, `valid=`, `method=`, `offered=`).

Only two reasons may say "wrong password": `handshake-failed` on a passphrase network (message 2 sent, message 3 never
came) and `eap-password` (MSCHAPv2 E=691). `handshake-start` (no message 1), `eap-no-server` (RADIUS silent), assoc/auth
codes, certificate problems, DHCP, no-internet each have their own text.

| token | meaning |
|---|---|
| no-network / auth-timeout / auth-denied / assoc-timeout / assoc-denied | link layer (status code in `status=`) |
| handshake-failed / handshake-start | 4-way handshake |
| eap-no-server, eap-no-method, eap-rejected, eap-protocol, eap-tls | EAP exchange (`offered=` lists the methods the server asked for) |
| eap-password (691), eap-password-expired (648), eap-account-disabled (647), eap-restricted (646/649), eap-server-proof | inner MSCHAPv2 |
| cert-unknown, cert-pin-mismatch, cert-untrusted, cert-name, cert-expired, cert-clock | server certificate |
| dhcp-no-lease, no-internet, internal | after the link |

## Automatic setup
- Method `auto` (default): the AP only says "802.1X"; the peer takes whichever of PEAP / TTLS the server proposes and Naks
  anything else listing both. If the server then fails, the reason is `eap-no-method` and the types it asked for are shown.
  Inner method: PEAP = MSCHAPv2; TTLS = PAP (inside TLS). TTLS inner MSCHAPv2: `--inner mschapv2` (wlan.eap `inner mschapv2`); no per-SSID memory of the settled method yet.
- Server certificate, default = trust on first use with a question: without CA and pin, the handshake runs, user name and
  password are NOT sent, the attempt ends with `cert-unknown` and shows subject / issuer / SHA-256. "Connect" then stores the
  fingerprint for that SSID (`/etc/wlan.profiles`, last field of the `E` line) and reconnects with `--pin`. A later
  different certificate = `cert-pin-mismatch` (possible evil twin). `trust first` (silent TOFU), `trust none`, `ca`+`domain` remain.
- Advanced: `wlanctl connect SSID --eap auto|peap|ttls --user U --password P [--anon A] [--ca PEM] [--domain NAME] [--pin HEX64] [--trust none|first]`.

## Gates
`tools/wlanfail/run.sh` (reasons/mappings/readers), `tools/eap/run.sh` (peer vs hostapd + scripted fake servers: PEAP, TTLS,
Nak to unsupported, 691, unknown cert, pin mismatch, expired, clock; conf file), `tools/wlanprof/run.sh` (pin in profile).
