# tools/tailn

Gate `tailn`: `kernel/user/tail.fi` accepts the GNU short form `tail -N` and `tail -n N` up to 64 lines.
`run.sh` builds the kernel, boots a script and compares against the pre-fix `tail.fi` (commit `88b2ededf^`) as counter-proof.
