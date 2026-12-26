# cryptotab

Host gate for `lib/crypto`: the hash, stream and block functions against
independent implementations (`check.py`), and a lint that rejects constant
tables built inside a function (`lint.py`), which the compiler would refill on
every call.

Run: `bash tools/cryptotab/run.sh` (needs the Python package `cryptography`).
