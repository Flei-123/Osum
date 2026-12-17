# lib/sysext

System extensions an app may register (autostart, right-click entries, tray icon, default app, hotkey) -- one table, one
decision, no per-point code. Design and state: `docs/SYSTEM-EXTENSIONS.md`.

- `points.fi` -- the extension-point table (name = right name in `perm=`, apprights bit, limit per app, needs confirmation).
- `registry.fi` -- the entries and THE decision `register(app, point, key, label, ceiling, mask)`; confirm/remove/uninstall/revoke.
- `text.fi` -- `/etc/sysext.conf` text form and the sanitised audit line.
- `store.fi` -- load/save of `/etc/sysext.conf` and the two hooks (`remove_app_hook`, `revoke_hook`); `save` also syncs `/etc/handlers.conf`.
- `handlers.fi` -- the `defaults` point as tagged lines of `/etc/handlers.conf` (pure text rewrite).

No profile line: importable from the kernel and the host. Callers: `kernel/user/sysextd*` (broker), `kernel/user/apprights.fi` (hooks), `kernel/user/autostartext.fi` (autostart consumer).
Tests: `bash tools/sysext-host/run.sh` (host test + 17 mutations + kernel-profile compile check), `bash tools/sysext/run.sh` (QEMU: broker, hooks, handlers.conf).
