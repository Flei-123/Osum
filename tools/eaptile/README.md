# tools/eaptile

Gate `eaptile` (QEMU): the enterprise (802.1X) tile of the quick-settings Wi-Fi page (`kernel/user/netexpand/nxenterprise.fi`, hosted by `kernel/user/qsnet/qsnpanel.fi`).

- `run.sh [<outdir>]` — fake enterprise network `Corp-EAP` (`/etc/qsnetfake` = `0e`, see `kernel/user/qsnetfake.fi`), light/dark at 100 % and 200 %, plus two counter-proofs on tree copies (old message, submit without storing). Start through `/root/jarvis/bin/heavy`; photos `open`, `missing`, `filled`, `saved` stay in the out dir.
- `check.py <stage> <picture>` — OCR judge per stage.

The fake 8265 access point has no 802.1X server: the eapd verdict is gated by `tools/eap` (hostapd), the profile store by `tools/wlanprof`.
