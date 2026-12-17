# lib/sysext

System extensions an app may register (autostart, right-click entries, tray icon, default app, hotkey) -- one table, one
decision, no per-point code. Design and state: `docs/SYSTEM-EXTENSIONS.md`.

- `points.fi` -- the extension-point table (name = right name in `perm=`, apprights bit, limit per app, needs confirmation).
- `registry.fi` -- the entries and THE decision `register(app, point, key, label, ceiling, mask)`; confirm/remove/uninstall/revoke.
- `text.fi` -- `/etc/sysext.conf` text form and the sanitised audit line.

No profile line: importable from the kernel and the host. Callers: none yet (the broker is the next step).
Tests: `bash tools/sysext-host/run.sh` (host test + 13 mutations + kernel-profile compile check).
