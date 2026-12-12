
- `sign-speicher.sh [--check]`: writes the `<pkg>.opk.sig` that `stored` and `opk install` require next to every `speicher/<xx>/<sha>.opk` (system key bundle, verified against `osum/aktuell/schluessel.pub`). Run it after any publish that adds `.opk` files to `speicher/`.
