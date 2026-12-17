<!-- SPDX-License-Identifier: GPL-2.0-only -->
# System extensions: apps that change the system, with rights (17.12.2026)

Goal: tools in the style of PowerToys may extend the system -- start at login, add right-click entries, show a tray icon,
ask to become the default app, bind a global shortcut, change settings over the bus -- **without an all-powerful admin
mode**. Every extension is a *right of its own*, default deny, granted by the person, shown and revocable in App info,
decided at ONE place and written to an audit line. Drivers and kernel modules are explicitly **out of scope**: they stay
store-only and signed (`docs/DRIVER-STORE.md`); no right in this document loads code into the kernel.

Builds on `docs/APP-RECHTE-ENERGIE.md` (rights model: `perm=` ceiling, grant table, `/etc/apprights.conf`) and
`docs/ACTION-BUS.md` (broker rights, grants, audit).

## 1. The scheme: one table, no special cases

An *extension point* is one row in `lib/sysext/points.fi`: name, apprights bit, limit per app, "needs confirmation".
The name of the point is also the name of the right in `perm=`.

| point = right in `perm=` | what the app may register | key of an entry | limit per app | confirmation |
|---|---|---|---|---|
| `autostart` | start at login | `main` | 1 | grant dialog on first use |
| `shell.contextmenu` | entries in the Explorer/desktop right-click menu for named file types | file type, e.g. `.png` | 8 | grant dialog on first use |
| `tray` | one status icon in the taskbar tray | `main` | 1 | grant dialog on first use |
| `defaults` | ask to become the default app of a file type | file type | 8 | grant dialog on first use **and the person confirms every request** (entry stays *pending*, invisible to every consumer, until then) |
| `hotkey` | a global shortcut for a named bus action (exists since W-S3, `docs/HOTKEYS.md`) | shortcut name | 8 | grant dialog on first use |
| `settings.<area>.write` | change settings of one area over the bus | bus rule, not this registry | -- | see section 4 |

Adding a point = one row in `points.fi` (+ a bit in `lib/apprights/policy.fi` if it needs a new right) and one consumer
that reads `registry.active_count/entry_*`. Registry, broker, App info, revoke and uninstall have no per-point code.

## 2. The decision (`lib/sysext/registry.register`)

The registry never trusts the caller. It is handed the app's CEILING (`perm=` of the bundle INFO) and its GRANT MASK and
answers, in this order:

1. `R_BAD` -- unknown point, bad app name, key with space/control character, empty or too long text.
2. `R_UNDECLARED` -- the right is not in `perm=`. Can never be granted, **no dialog is shown** (the ceiling of AR-2).
3. `R_ASK` -- declared, not granted. The broker shows the **system-owned grant dialog** (drawn by the system, the app has
   no handle on it, it cannot click it: only an unlabelled caller can set a grant -- kernel check `do_origin`). After
   "Allow" the app asks again.
4. `R_DUP`, `R_LIMIT`, `R_FULL` -- same entry twice, per-app limit, table (64) full.
5. `R_OK` (active) or `R_PENDING` (`defaults`: waits for `confirm`).

Callers: `confirm()` refuses any `app:<name>` label (an app cannot confirm its own request); `remove()` lets an app remove
only its own entries, the person's tools any.

## 3. Revoke, uninstall, audit, persistence

- **Revoke** -- `drop_revoked(app, mask)` removes the entries whose right is no longer granted (also after the ceiling was lowered). Revoking `tray` removes the icon, not the app's other extensions.
- **Uninstall** -- `remove_app(app)` removes every entry of the app, pending ones too. The uninstaller calls it next to the grant cleanup; there is no second place that stores entries (no leftovers by construction).
- **Audit** -- `text.audit_line` gives one line per attempt, refused ones too: `sysext <verb> app=<app> point=<point> key=<key> result=<result>`. Values chosen by the app are sanitised, so a hostile key cannot forge a second line or a `result=` field.
- **Persistence** -- `/etc/sysext.conf` (system-owned, `text.serialize/parse`): `<point> <app> <a|p> <key> <label>`. After a load the broker calls `drop_revoked` with the current grants, so a file edited by hand or left over from an older grant cannot resurrect a right.

## 4. `settings.<area>.write` over the bus

Verified against `etc/settings.schema` (the table is generated and checked by `tools/sysext-host/run.sh`, so it cannot drift):
the broker decides a keyed call by the name `settings.<key>` and the risk of the schema, so a rule/grant such as
`settings.display.*` gives an app one area. Keys of risk `critical` ALWAYS ask the person (never grantable: Wi-Fi, DHCP,
update channel/auto, crash reports, remote control). `act grant <client> <glob> write [seconds]` makes timed or permanent
grants; `act rights` lists them; every change is journalled and undoable (`settings.undo`).

<!-- AREAS:START -->
| area | keys an app may be granted | critical keys (never grantable) |
|---|---|---|
| `settings.debug.*` | 3 | 0 |
| `settings.display.*` | 6 | 0 |
| `settings.locale.*` | 1 | 0 |
| `settings.lock.*` | 1 | 0 |
| `settings.mouse.*` | 4 | 0 |
| `settings.net.*` | 1 | 2 |
| `settings.pointer.*` | 1 | 0 |
| `settings.power.*` | 9 | 0 |
| `settings.privacy.*` | 0 | 1 |
| `settings.remote.*` | 1 | 10 |
| `settings.sound.*` | 3 | 0 |
| `settings.store.*` | 3 | 0 |
| `settings.terminal.*` | 1 | 0 |
| `settings.touchpad.*` | 28 | 0 |
| `settings.update.*` | 1 | 2 |
| `settings.wallpaper.*` | 9 | 0 |
<!-- AREAS:END -->

## 5. Where it is shown

- **App info** (Settings > Apps > <app>): the page loops over all rights of the app's `perm=` through `policy.name_of_bit`, so the four new rights appear as toggles as soon as they are declared (`AP_NRIGHTS` = `policy.N_RIGHTS` = 17). The toggle goes through `/bin/apprights`, i.e. the same grant table and `/etc/apprights.conf` as every other right.
- Bus grants of `settings.<area>.write` are listed on the System page "App rights" (`act rights`), **not yet** on the per-app App info page (gap, section 7).
- Settings > Apps > Startup lists the autostart entries of apps (`lib/autostart/model.fi`); registrations of the `autostart` point are to be merged there as `KIND_PACKAGE` rows (gap, section 7).

## 6. SDK (`docs/SDK.md`)

Declare in the INFO file, e.g. a PowerToys-style helper: `perm=tray,autostart,shell.contextmenu`. `osdk check` knows the four
names; `autostart` and `defaults` are *enforced* (broker + consumer exist), `tray` and `shell.contextmenu` are still reported
as *declared only* (warning, `--strict` refuses) because no consumer reads their entries yet and a right that nothing applies
must not be advertised as enforced.

## 7. State (honest)

Built and gated on the host (`bash tools/sysext-host/run.sh`, 13 mutations, `bash tools/apprights-host/run.sh`):
four new rights (bits 13..16, sensitive, never in the automatic grant `P_SAFE`), the point table, the registry with its
decision order, revoke/uninstall/confirm/limit rules, the text forms and the audit line. Flags moved above the rights:
`F_SANDBOX` 262144, `CEIL_NONE` 1048576 (a ceiling holding a new right is no longer mistaken for "none").

**Built (17.12., broker + consumers, gate `bash tools/sysext/run.sh`, QEMU):**
- `/bin/sysextd` (`kernel/user/sysextd.fi`, `sysextd/{apply,ask,report}.fi`): bus provider `a.sysext`, manifest `etc/actions.d/sysext.actions`, started by the session next to `axd`. The caller is the kernel's `@client=app:<name>` label (an unlabelled caller is `not_an_app`, `--as user` from an app is still the app). Writes `/etc/sysext.conf` and `/var/log/sysext.log` (also on the serial line).
- Questions: grant and confirm are the system-owned trust dialog (`sysext.grant`, `sysext.confirm` rows in `trusttext.fi`); with no screen the person answers with `act call sysext.answer no=<n> verdict=yes|no` (user shell only, `sysext.pending` lists them). A repeated request keeps ONE question (dedupe); a granted right is written by `/bin/apprights set`, the same writer as the Settings toggle.
- Hooks: `lib/sysext/store.fi` `revoke_hook` (called by `apprights set`, so the Settings toggle too) and `remove_app_hook` (called by `apprights forget`, which `opk remove` runs). The file is the source of truth: every writer does load -> change -> save.
- Consumers: `autostart` -> `kernel/user/autostartext.fi` adds active entries as package rows of the Startup page and the login runner (`autostartsrc.load`). `defaults` -> `lib/sysext/handlers.fi` rewrites `/etc/handlers.conf` on every save: active confirmed defaults as tagged lines (` # sysext`) in FRONT (handler.fi takes the first match), untagged lines untouched; revoke/unregister/uninstall need no code of their own.

**Not built yet:**
1. `tray` consumer: the tray host (`trayapps`/`trayreg`, `/run/tray.items`) still takes items from any process; it must filter by `store.load` + `registry.active_count(points.X_TRAY)` for third-party owners. Not touched: no way to test the taskbar here.
2. `shell.contextmenu` consumer: Explorer/desktop menu builder next to `lib/filetype` (branch `staff/orientos-mxr7hbea`, not in main). Interface is ready: `store.load()` then `registry.entry_*` for `points.X_CTXMENU` (key = file type, label = text).
3. A Settings page for `defaults` entries ("Default apps") and the INFO-declared `autostart=` rows are still not gated by the right (existing behaviour, the person toggles them on the Startup page).
4. App info rows for bus grants of `settings.<area>.write`.
5. The grant/confirm dialog on a real screen is not covered by `tools/sysext/run.sh` (the guest has no screen; `tools/trustdlg` covers the dialog itself).
