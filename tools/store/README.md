
- `sign-speicher.sh [--check]`: writes the `<pkg>.opk.sig` that `stored` and `opk install` require next to every `speicher/<xx>/<sha>.opk` (system key bundle, verified against `osum/aktuell/schluessel.pub`). Run it after any publish that adds `.opk` files to `speicher/`.
- `opk-feed-live.sh <pkg.opk> ["<note>"]`: puts one package into the signed device feed (`osum/aktuell`, new revision, same-name package replaced, all others kept). Devices install from that INDEX, not from `apps.tsv`; `certus-opk-live.sh` calls it. Gate: `storecat` (catalog version == INDEX version).
