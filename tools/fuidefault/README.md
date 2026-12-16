# tools/fuidefault

Gate `fuidefault`: fUi default/cancel keys (`kernel/user/fuiscene/fsdefault.fi`).

- `run.sh` static check that each converted dialog registers its key, then boots `/bin/fdeftest` (`kernel/user/fdeftest.fi`) in QEMU and drives it with `drive.py`: Enter in the entry -> default key, Esc -> cancel key, Enter in the memo -> line break.
- Counter-proof: a mutant tree where `fsrun.pump` ignores the default key.
