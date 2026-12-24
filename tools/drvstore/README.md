# tools/drvstore

Gate `drvstore` (`run.sh`, QEMU): driver store scan/bind, `drvctl` list/match/install/remove/ban/unload, firmware requests, counter-proofs.
`atomic.part.sh` is sourced by `run.sh`: atomic install, refusal of invalid packages (installed copy stays), boot fallback to the previous package, `/proc/drivers` refusal reasons.
`guard.part.sh` is sourced by `run.sh` too: the boot-loop protection (`kernel/bus/drvguard.fi`). A driver that hangs in its bind (`module/store/hangdemo.fi`), pulled plugs before and after the settle time, `drvctl retry`, an unwritable record directory, app modules, a mutant kernel without the record (must loop) and a ratchet on module load call sites.
`manual.part.sh`: manifest key `bind=manual`: no boot-time or late bind, `drvctl load` binds it (with the auto counter-proof).
`mkpkg.py` builds and checks signed packages (`build`, `check`); `host.sh` and `hw.sh` are host/hardware helpers.
Callers: the Wi-Fi package build script (runs `mkpkg.py check` after every build), the `tiers`, `drvrequires`, `drvtest` gates.
