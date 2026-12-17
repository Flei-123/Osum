# tools/settingsstruct

Host gate `settingsstruct`: Settings > Bluetooth & devices lists Mouse and Touchpad as sibling pages; the Mouse page
(`kernel/user/settings/setinput.fi`) holds only mouse entries, all touchpad entries live on the Touchpad page
(`setpadpage.fi`), and no message key is on both. Also checks the Mouse page title and search keywords.

- `run.sh` -- entry point, with a planted-mutant counter-proof.
- `check.py` -- the static check.
