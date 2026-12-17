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
| `settings.touchpad.*` | 16 | 0 |
| `settings.update.*` | 1 | 2 |
| `settings.wallpaper.*` | 9 | 0 |
<!-- AREAS:END -->

## 5. Where it is shown

- **App info** (Settings > Apps > <app>): the page loops over all rights of the app's `perm=` through `policy.name_of_bit`, so the four new rights appear as toggles as soon as they are declared (`AP_NRIGHTS` = `policy.N_RIGHTS` = 17). The toggle goes through `/bin/apprights`, i.e. the same grant table and `/etc/apprights.conf` as every other right.
- Bus grants of `settings.<area>.write` are listed on the System page "App rights" (`act rights`), **not yet** on the per-app App info page (gap, section 7).
- Settings > Apps > Startup lists the autostart entries of apps (`lib/autostart/model.fi`); registrations of the `autostart` point are to be merged there as `KIND_PACKAGE` rows (gap, section 7).

## 6. SDK (`docs/SDK.md`)

Declare in the INFO file, e.g. a PowerToys-style helper: `perm=tray,autostart,shell.contextmenu`. `osdk check` knows the four
names; until the broker is wired they are reported as *declared only* (warning, `--strict` refuses), because a right that
nothing applies yet must not be advertised as enforced.

## 7. State (honest)

Built and gated on the host (`bash tools/sysext-host/run.sh`, 13 mutations, `bash tools/apprights-host/run.sh`):
four new rights (bits 13..16, sensitive, never in the automatic grant `P_SAFE`), the point table, the registry with its
decision order, revoke/uninstall/confirm/limit rules, the text forms and the audit line. Flags moved above the rights:
`F_SANDBOX` 262144, `CEIL_NONE` 1048576 (a ceiling holding a new right is no longer mistaken for "none").

**Not built yet** (each is a consumer of the registry, the table needs no change):
1. The **broker**: a service that receives `register/unregister` from a labelled app (label comes from the kernel, never from the message), runs `registry.register`, shows the grant/confirm dialog and writes `/etc/sysext.conf` plus the audit line. Today there is no caller, so no extension is applied.
2. Consumers: Startup page and `autostartrun` (autostart), Explorer/desktop menu builder next to the central file-type registry (`lib/filetype`, Branch `staff/orientos-mxr7hbea`, not in main when this was written; `shell.contextmenu` keys are its extension kinds, `defaults` is its "Always this app" writer), tray host (`trayapps`), `hotkeyd` already checks `hotkey`.
3. Hooks: uninstall (`remove_app`), revoke in the Settings toggle and `apprights set` (`drop_revoked`).
4. QEMU gate with counter-probes at the broker (the host gate proves the decision, not the wiring).
5. App info rows for bus grants of `settings.<area>.write`.
