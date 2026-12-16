# tools/storeabi

Gate for the Store package ABI guard (`docs/APP-STORE-SPLIT.md`): a package with `abi=` above the kernel app ABI is
refused by `opk install` / `opk update`, `abi=` equal or missing (= 1) installs, the refused update is flagged in
`opk catalog` (column 7) so the Store shows "Needs a system update".

- Entry point: `bash tools/storeabi/run.sh [--keep]` (QEMU, run through `heavy`).
- Code under test: `kernel/user/opk/opkabi.fi`, `opkpkg.abi_ok`, `opkcat`, `kernel/user/stored.fi`, `kernel/user/store/*`.
