# Start menu search providers

One search bar finds everything: programmes, Settings pages, files, Store entries, system commands, the
answer to a calculation, and the content of apps that opt in. Every source is a **provider** behind ONE
interface; the launcher merges all answers into **one list sorted by relevance** (no best-match card).
Models: GNOME Shell `SearchProvider2`, KDE KRunner, PowerToys Run, Spotlight.

Status legend: **built** = in main and covered by `tools/startsearch/run.sh` (host) or compiled into the launcher;
**planned** = specified here, not written (see "What is not built yet").

## 1. The in-process interface (built)

`lib/startsearch/provider.fi`, one struct per source, registered in `kernel/user/launcher/lnprov.fi`:

| callback | meaning |
|---|---|
| `cats` | bit mask of the category chips (All, Apps, Documents, Settings, Folders) in which the provider takes part; others are not even asked |
| `query(term, max) -> n` | keeps up to `n` hits inside the provider |
| `ref_at(i)` | payload of hit `i` (an opaque number: app index, page id, file index, result id, ...) |
| `key_at(i)` | sort key of hit `i` (section 3); read right after `query` |
| `title/subtitle/icon(ref)` | how the row looks |
| `open(ref)` | Enter / click on the row; also action 0 of the detail panel |
| `kind(ref)` | the kind text of the row in the detail panel ("App", "Setting", "File", "Calculator", ...) |
| `action_count(ref)`, `action_label(ref, i)`, `action_run(ref, i)` | the actions the detail panel offers for the row (1..`ACTION_MAX` = 6); action 0 is `open`, `action_run` runs the others |

Built-in providers (registration order = tie order): calculator, apps, commands, Settings pages, in-app index,
Store, files. `lib/startsearch/merge.fi` asks them in that order and merges; **nothing in `lnfind` knows a provider by name**
(`lnrows.log_rows` names them only for the serial log the gates parse).

### Detail panel

Right of the one result list stands the detail panel (`kernel/user/launcher/lndetail.fi`, like the Windows 11 search): it shows the
row under the list cursor (row 0 after a new search; arrow keys, hover and click move it): big icon, title, kind and subtitle in a
header card (serial rect id=7), and the actions of that row as a list below (rect id=8, click or Enter runs one). The panel knows no
provider: all texts and actions come from the callbacks above; shared texts and defaults are in `kernel/user/launcher/lnact.fi`.

| provider | kind | actions |
|---|---|---|
| apps | App | Open, Open file location, Pin to Start, Pin to taskbar, Uninstall (opens the app's Store page: the Store asks and refuses system apps) |
| Settings pages | Setting | Open |
| Store hits | Store app | Open in Store |
| files / folders | File / Folder | Open, Open folder |
| calculator | Calculator | Copy result |
| commands | Command | Run |
| in-app index, bus rows | In-app result | Open (a bus row's metas carry title, subtitle and id only, so the panel has no more to offer) |

The panel is shown while the window is tall enough for it (`lngeom.detail_wide`); a short window keeps the narrow layout.

## 2. External providers over the action bus (built)

An app becomes a provider by declaring it in INFO and in its `ACTIONS` file (docs/ACTION-BUS.md section 3):

```
search=bus:notes           INFO: "I answer search requests under the action prefix notes.search"
```
```
action notes.search.query   read  "Result ids for the search words"
  arg terms string required "The words typed, one string"
  returns ids string "Result ids, one per line, best first, at most 20"
action notes.search.metas   read  "Title, subtitle and icon for result ids"
  arg ids string required "Result ids, one per line"
  returns metas string "per id one line:  id TAB title TAB subtitle TAB icon"
action notes.search.activate write "Open one result"
  arg id string required "A result id from query"
  arg terms string "The words typed"
action notes.search.open_full write "Open the app with the search words (optional)"
  arg terms string required "The words typed"
```

Rules:

* **Same four calls for every app** (`query`, `metas`, `activate`, optional `open_full`); the launcher has no per-app code.
  Mirrors `GetInitialResultSet` / `GetResultMetas` / `ActivateResult` / `LaunchSearch`.
* **Rights.** `query` and `metas` are `read` actions through the broker like every other call: the launcher is
  the client, the broker checks the user's grants, a sandboxed app receives only the `terms` string and
  returns ids; it never sees the launcher, other rows or the file index. `activate` / `open_full` are `write`.
* **Async with a deadline.** The launcher sends `query` to every provider at once and does not wait for the slowest:
  built-in providers answer synchronously, bus providers get **150 ms** per provider. Rows from a provider that
  answers later are **appended** to the list when they arrive (the table is rebuilt, the selection stays on the same row).
  A provider over the deadline is logged (`launcher: provider slow name=... us=...`) and skipped for the term after three strikes.
* **Running or startable.** `app_not_running` makes the launcher start the app once (hidden, `start` with `--provider`)
  and retry within the same deadline; an app that cannot be started is skipped and logged.
* **Failure is local.** `err ...`, a crash of the provider, a timeout, ids that `metas` does not know, or garbage
  lines drop **only that provider's rows**; the list and the other providers are unaffected. `activate` on an id
  that no longer exists answers `err bad_arg`; the launcher keeps the menu open.
* Keys of a result row: `id` is opaque, at most 63 octets, no TAB; title 47, subtitle 63, icon 31. At most 8 rows per provider, 4 bus providers.
* **Built as:** `lib/startsearch/busrows.fi` (state machine: WANT/WAIT query, WANT/WAIT metas, DONE, FAILED, SKIPPED; clock
  passed in) + `busreply.fi` (reply parser and row storage), `kernel/user/launcher/lnbus.fi` (transport: posts the requests
  without waiting through `actcli.post`, collects replies in the main loop, starts the app on `err app_not_running`),
  `pvbus.fi` (the provider in the registry), `lnfind.refresh_late` (rebuild keeping the selected row). Serial lines:
  `launcher: bus provider [<prefix>] slow ms=150`, `... rows=<n>`, `... failed`.
* **Deadline.** 150 ms marks a provider slow (it is still waited for); 1500 ms (`HARD_MS`) frees its slot as a failure.
  Three failures in a row = skipped for 30 s. A success resets the count. Replies of an older term are ignored (request id carries the term's epoch).
* **Rank cap of third-party rows.** Tier of title/subtitle match, never better than "prefix" (so an exact app name or a calculation stays above), no match = "info", kind in-app.
* **Not built:** `open_full` (the "show all results in the app" row), the provider's own icon name (the row shows the declaring app's icon),
  the right `search.provide` in the rights table (today `query`/`metas` are `read`, `activate` is `write`, decided by the broker like every call).

Sort key of external rows: tier of the title/subtitle match computed by the launcher (section 3), kind `in-app`.
The app only returns ids in its own best-first order, which breaks ties.

## 3. One score for all rows (built)

`lib/startsearch/rowkey.fi`. Smaller sorts first:

    tier (exact < prefix < word start < acronym < substring < keyword < typo < info < fuzzy; fui.searchrank)
    | kind (calculator, app, command, setting, in-app, store, file)
    | recent use (startuse count, learned query)

Tier is the most significant part: an exact Settings page beats a substring programme. File names count four tier steps worse (`rowkey.from_file_key`), so typing a programme's keyword and pressing Enter starts the programme, while an exact file name still beats a keyword hit. The calculator row has key 0
and is always on top. Equal keys keep provider registration order, then the provider's own hit order, so the same
term over the same data always gives the same list. Enter starts row 0, Up/Down move through the one list.

## 4. Manifest key `search=`

Comma separated sources in INFO (read by `appdir`, listed in docs/manifest-v2.md):

| source | built | meaning |
|---|---|---|
| `pages` | yes | the app's pages are searchable: the Settings provider is on while an installed app declares it (Settings does) |
| `files` | yes | the app browses files: the file name provider is on while an installed app declares it (Explorer does) |
| `index:<absolute path>` | yes (interim) | static index file, one line `title TAB subtitle TAB argument` (`lib/startsearch/indexline.fi`); a hit starts the app with the argument. Offline fallback for apps that cannot answer live |
| `bus:<prefix>` | yes | the live protocol of section 2 (`tools/searchbus/run.sh`) |

Store, Editor and Mail add themselves later with `search=bus:<prefix>` and four actions; no launcher change.

## 5. Other providers

* **Calculator** (`lib/startsearch/calc.fi` + `calcfmt.fi`, pure, no eval): `+ - * / x : ^ %`, parentheses, `sqrt abs round floor ceil`,
  `15% of 80`, comma or dot as decimal mark. Needs at least one operator or function (a bare `2048` is not a calculation).
  Enter copies the result to the clipboard.
* **Commands** (`pvcmd.fi`): shut down, restart, lock, sign out, Wi-Fi settings, toggle dark mode; titles and synonyms in
  `locale/*/messages` under `launcher.cmd.<name>[.keys]`. From three typed letters on. Shut down and restart ask for confirmation as in the power menu.

## 6. What is not built yet

* `open_full`, provider icons, the `search.provide` right (section 2). No real app declares `search=bus:` yet: Settings and
  Explorer still answer in-process (`pages`, `files`); moving them to the bus would only add a round trip while the launcher is their only caller.
* Section headers inside the list (optional wish).
* "Run as ..." (administrator, other network view) in the detail panel: OrientOS has no such start path in the launcher yet.
* QEMU run of the new commands and the calculator row on a device (host tests and compile only).

## 7. Tests

`bash tools/startsearch/run.sh` (host, seconds): calculator (38 checks), sort key, provider registry + merge (17 checks: order,
category filter, cap, determinism, index line parser), bus state machine (31 checks: timeout, error, unknown/duplicate ids, stale reply, strikes, rank cap) and "the launcher compiles with every provider registered".
QEMU: `tools/searchbus/run.sh` (test provider `kernel/user/searchdemo.fi`: start on demand, ghost id, error, hang, slow/late rows, refused activate, undeclared counter-proof), `tools/searchrank/ui.sh` (ranking on the real menu), `tools/startdetail/run.sh` (detail panel follows the selection, mutant without follow must fail), `startnav`, `startrecent`, `startsmall`, `startctx`, `startheads`, `powermenu`, `startfresh`, `k15`.
