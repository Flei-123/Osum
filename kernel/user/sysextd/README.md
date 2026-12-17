# kernel/user/sysextd

Parts of the system-extension broker `/bin/sysextd` (`kernel/user/sysextd.fi` receives and dispatches).

- `apply.fi` -- what the broker does: register, unregister, the person's answers, the audit line. The decision itself is `lib/sysext/registry.register`.
- `ask.fi` -- the open grant/confirm questions (deduped queue) and the system-owned dialog shown for them.
- `report.fi` -- read-only answers `sysext.list` and `sysext.pending`.

Manifest: `etc/actions.d/sysext.actions`. Design: `docs/SYSTEM-EXTENSIONS.md`. Test: `bash tools/sysext/run.sh` (QEMU, counter-probes), `bash tools/sysext-host/run.sh` (host).
