# tools/wlan

Tests of the Wi-Fi stack (`lib/wlan`, `kernel/net/wlan_*.fi`, `kernel/drv/net/wlan`).

- Host tests, seconds: a Firn harness plays the card or the access point, a Python judge knows the right bytes, mutants of the
  library must fail (`libmutant.sh`). `ops`, `leave` (commands of the native driver), `join`, `conf` (the way into a
  network, retries), `link`, `lw2`, `nic`, `sae`, `fh7000`, `fh8000`, `iwl`, `iwlm2`.
- QEMU gates, minutes: Osum boots with the model card of `kernel/drv/net/wlan/testbed` (`libcard.sh`). `auto` (join after the
  boot), `rejoin` (joins that fail for a long time), `net`, `dns`, `flap`, `bulk`, `rekey`.
- `run.sh` (gate `wlan`): crypto and frames against published vectors.
- One script = one gate `wlan-<name>` in `tools/qa/gates.tsv` and `tools/qa/runners.tsv`.
