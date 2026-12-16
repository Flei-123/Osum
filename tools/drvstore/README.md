# tools/drvstore

Gate `drvstore` (`run.sh`, QEMU): driver store scan/bind, `drvctl` list/match/install/remove/ban/unload, firmware requests, counter-proofs.
`atomic.part.sh` is sourced by `run.sh`: atomic install, refusal of invalid packages (installed copy stays), boot fallback to the previous package, `/proc/drivers` refusal reasons.
`mkpkg.py` builds and checks signed packages (`build`, `check`); `host.sh` and `hw.sh` are host/hardware helpers.
Callers: the Wi-Fi package build script (runs `mkpkg.py check` after every build), the `tiers`, `drvrequires`, `drvtest` gates.
