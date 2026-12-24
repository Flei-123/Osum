# WLAN Enterprise (802.1X) and failure reasons

## Failure reasons (one enum)
`lib/wlanfail/reason.fi` is the only list of causes. Flow: join result (`J_*`) or supplicant failure ->
`wlanfail.reason` -> `/proc/wlan` `auto=... fail=<token> [status=<802.11 code>]` -> `kernel/user/netexpand/nxfail.fi`
-> locale `wlan.fail.<token>` (text) + `wlan.fail.<token>.hint` (what to do). For 802.1X the supplicant (`eapd`) hands
its reason to the kernel with the EAP answer code `-16 - reason`, and writes details to `/run/eapd.status`
(`failed <token> server=<sha256>`, `subject=`, `issuer=`, `valid=`, `method=`, `offered=`).

## One link state for both drivers
While joining and while up, `/proc/wlan` carries `conn [rssi=-<dBm>] ssid=<name>` (written from the
chip-independent auto-join layer; parser `lib/wlanfail/view.fi`). Settings, the flyout title and the tray
level read this line, not the saved configuration. With a linuxkpi driver the device line is
`linuxkpi radio mac=..` and the counters of the native iwl driver are not printed. The radio uses the
card's own MAC (`wiphy->perm_addr`); an older driver package without that entry keeps the fixed
`02:4c:4b:50:49:01`. A failed attempt leaves the network at once (`autojoin.abandon`).

## Diagnosing a failed login
`/run/eap.trace` (running or last attempt) and `/var/log/eap-failed.trace` (last failed one, survives a
reboot): time, SSID, one line per EAP packet (direction, code, type, id, length, TLS messages and alerts,
certificate count, FORM of the outer identity). Never a user name, password, hash or key.

Only two reasons may say "wrong password": `handshake-failed` on a passphrase network (message 2 sent, message 3 never
came) and `eap-password` (MSCHAPv2 E=691). `handshake-start` (no message 1), `eap-no-server` (RADIUS silent), assoc/auth
codes, certificate problems, DHCP, no-internet each have their own text.

| token | meaning |
|---|---|
| no-network / auth-timeout / auth-denied / assoc-timeout / assoc-denied | link layer (status code in `status=`) |
| handshake-failed / handshake-start | 4-way handshake |
| eap-identity | EAP-Failure right after the identity: login name / outer identity refused, password not checked |
| eap-no-server, eap-no-method, eap-rejected, eap-protocol, eap-tls | EAP exchange (`offered=` lists the methods the server asked for); eap-tls = broken off before the tunnel stood, password not sent |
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
- Outer identity: field "Anonymous identity" in the connect dialog (empty = the user name is sent in clear).
  `DOMAIN\user` works; MSCHAPv2 keeps the domain out of the challenge hash.
- Advanced: `wlanctl connect SSID --eap auto|peap|ttls --user U --password P [--anon A] [--ca PEM] [--domain NAME] [--pin HEX64] [--trust none|first]`.

## Gates
`tools/wlanfail/run.sh` (reasons/mappings/readers), `tools/eap/run.sh` (peer vs hostapd + scripted fake servers: PEAP, TTLS,
Nak to unsupported, 691, unknown cert, pin mismatch, expired, clock; conf file; server variants against
`eapol_test` when `EAPOL_TEST` is set, and the trace never holding name or password), `lkpilink` (link state of
the linuxkpi driver in QEMU), `tools/wlanprof/run.sh` (pin in profile).
