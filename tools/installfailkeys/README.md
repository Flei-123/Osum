# installfailkeys

Gate: every installer failure reason and account step key (`installer.fail.r00..`, `installer.acct.f00..`) resolves to a de+en message.

- Entry point: `bash tools/installfailkeys/run.sh` (wraps `tools/install/failkeys.py`).
- Counter-proof: digit offset 18 must report missing keys.
- Source of keys: `kernel/user/instfail.fi`; catalogs `locale/{de,en}/messages`.
