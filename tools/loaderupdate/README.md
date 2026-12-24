# tools/loaderupdate

Gate `loaderupdate`: a boot loader update can always be undone. `run.sh` (entry),
`chain.sh` (installed osboot tries a candidate), `system.sh` (`ota` on an installed disk),
`powercut.sh` + `replay.py` (power cut at every disk write, old-way counter-proofs),
`fixtures.sh` + `reset.s`/`hang.s` (test loaders). Code under test: `boot/uefi/candidate.fi`,
`kernel/user/ota/otaloader.fi`, `espfile.fi`, `kernel/fs/fat.fi` (`rename_over`).
