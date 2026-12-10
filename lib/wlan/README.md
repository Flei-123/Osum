# lib/wlan

Native Wi-Fi stack: 802.11 frames, scan/beacon parsing, WPA2 4-way handshake,
CCMP, the Intel iwlwifi driver (`iwl_*`) and the join flow. Background and
status: `docs/WLAN.md`.

## Entry points
- `join.fi` / `connect.fi`: scan -> choose -> auth/assoc -> 4-way -> data.
- `join_auth.fi`: the auth step (Open System or SAE), AKM choice (SAE first,
  WPA2-PSK fallback in transition mode), password and CSPRNG hooks.
- `wpa.fi`: EAPOL-Key parsing, PTK, MIC; `kdf.fi`: the 802.11 SHA-256 KDF.
- `beacon.fi`: RSN parsing and security class (AKM 8 = SAE).

## WPA3-Personal (SAE, group 19)
- `sae_field.fi`: P-256 field arithmetic, branch free on secret values.
- `sae_pwe.fi`: password element, hunting and pecking and hash to element (SSWU).
- `sae.fi`: commit, peer-commit checks, KCK/PMK/PMKID, confirm.
- `sae_frame.fi`: SAE auth frame bodies, anti-clogging token.
- `sae_auth.fi`: station state machine Committed -> Confirmed -> Accepted
  (token 76, H2E status 126 when the beacon RSNXE has the H2E bit).
- Native join uses it (AKM 8, MFPC in the RSN IE, key descriptor version 0);
  NOT in the linuxkpi shim; PMF frames (BIP/IGTK, SA Query) not handled.

## Tests
- `tools/wlan/sae.sh` (gate `wlan-sae`): IEEE 802.11-2020 Annex J.10 vectors
  plus `tools/wlan/sae_ref.py`, with mutants.
- `tools/wlan/{join,link,nic,lw2}.sh` and the other `wlan-*` gates in
  `tools/qa/runners.tsv`.
