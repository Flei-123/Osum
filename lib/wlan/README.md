# lib/wlan

Native Wi-Fi stack: 802.11 frames, scan/beacon parsing, WPA2 4-way handshake,
CCMP, the Intel iwlwifi driver (`iwl_*`) and the join flow. Background and
status: `docs/WLAN.md`.

## Entry points
- `join.fi` / `connect.fi`: scan -> choose -> auth/assoc -> 4-way -> data.
- `join_eap.fi`: 802.1X step after association (EAPOL type 0 <-> supplicant hook, PMK from EAP-Success, AKM 1); gate `eap` (framing) + `wlan-conf`. `join.fi` reaches it only through the `Join.eap_step` hook that `join_eap_set` installs (no import cycle).
- `wpa.fi`: EAPOL-Key parsing, PTK, MIC; `kdf.fi`: the 802.11 SHA-256 KDF.
- `beacon.fi`: RSN parsing and security class (AKM 8 = SAE).
- `macsel.fi`: the one seam between the join flow and a card. It picks the native driver (`iwl_ops.fi`) or the Linux
  driver (`macplan.fi`, the steps that `kernel/net/lkwifi.fi` carries out).

## Native Intel 8265 driver
- `iwl_ops.fi`: device operations for `macsel.fi`: bring-up, channel, keys, frames.
- `iwl_card.fi`: state `Mvm` and the transport (submit, poll, now); `iwl_cmdq.fi`: rings and command answers.
- `iwl_peer.fi`: an access point as the firmware sees it. `remove` leaves in the order of Linux: end the time event, drain
  and close the queue, disassociate the MAC with the old BSSID, remove the station, then the quota. Any other order
  brings the firmware down at the next scan.
- `iwl_session.fi`: air time before the association; every auth and assoc frame needs a running time event.
- `iwl_scan.fi`, `iwl_tx.fi`, `iwl_rx.fi`: scans, frames out, frames in. `iwl_mvm_*.fi`: command layouts.

## WPA3-Personal (SAE, group 19)
- `sae_field.fi`: P-256 field arithmetic, branch free on secret values.
- `sae_pwe.fi`: password element, hunting and pecking and hash to element (SSWU).
- `sae.fi`: commit, peer-commit checks, KCK/PMK/PMKID, confirm.
- `sae_frame.fi`: SAE auth frame bodies, anti-clogging token.
- NOT yet wired into `connect.fi`/`join.fi` or the linuxkpi shim.

## Tests
- `tools/wlan/sae.sh` (gate `wlan-sae`): IEEE 802.11-2020 Annex J.10 vectors
  plus `tools/wlan/sae_ref.py`, with mutants.
- `tools/wlan/README.md` lists the host tests and the QEMU gates.
