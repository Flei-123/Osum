# nokernelgui

Gate: guided GUI install (account typed, Install clicked, dialogs confirmed; no `now` mode, which ends the
installer after the run) without any reachable kernel image: live root without `/boot/osum.mb`
(`BOOT_KERNEL_COPY=0`), no `/proc/bootkernel` module, no stick. The run fails at the kernel search; a later tab
click (view rebuild) must not replace the failure with "done". Observed through the fuiscene text trace
(`wlib: text ... t=<text>`). Counter-proof: the build before the fix (`NOKERNELGUI_OLD_REF`, default cb923f03a)
draws the done text after the same click.

Known gap (10.12.): the text trace only reports table cells (header texts), never the installer's status
label -- with or without `/etc/uitrace` (`UITRACE=1`). The done-text checks are therefore blind and the
counter-proof stays red (7/1); listed in `tools/qa/expected-red.txt` until the status label is traced.

- Entry point: `run.sh` (registered as `nokernelgui` in `tools/qa/gates.tsv`); run under `/root/jarvis/bin/heavy`.
- Reuse builds with `NEW=<dir> OLD=<dir>` (output dirs of `tools/usbimg/build.sh`, built with `BOOT_KERNEL_COPY=0`).
- GUI driving: `tools/lib/instgui.sh` (rect centers from the installer's `rect` lines, click/type via QEMU monitor).
- Code under test: `kernel/user/installer/insstep.fi` (`build_status`, `FINISHED_OK/FAILED` in `insbase.fi`).
