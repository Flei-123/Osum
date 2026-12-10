# nokernelstatus

Gate: GUI installer run without any reachable kernel image (live root without `/boot/osum.mb`, no
`/proc/bootkernel` module, no stick). The run fails at the kernel search; a later tab click (view rebuild) must
not replace the failure line with "done". Observed through the fuiscene text trace (`wlib: text ... t=<text>`).
Counter-proof: the build before the fix (`NOKERNELSTATUS_OLD_REF`, default cb923f03a) draws the done text.

- Entry point: `run.sh` (registered as `nokernelstatus` in `tools/qa/gates.tsv`); run under `/root/jarvis/bin/heavy`.
- Code under test: `kernel/user/installer/insstep.fi` (`build_status`, `FINISHED_OK/FAILED` in `insbase.fi`).
