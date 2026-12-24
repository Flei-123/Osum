# Timeline: put the PC back to an earlier point (concept, r2027)

Status 23.12.2026: **concept plus host prototypes**. Nothing here is built into OrientOS. The feature stays **off by default** until it
has been checked on a real device. Tags: **[tree]** read in the sources, **[host]** measured on the Linux host, **[plan]** design.

## 1. What the user gets

A slider over the recent past. The user picks a moment, sees what is different, and presses "Go back". Files, open windows and WASM
apps return to that moment. "Now" is saved first, so going forward again is always possible.

| Part | Rewound? | How exact |
|---|---|---|
| Files in the user's home (`/users/<name>`) up to 64 MiB each | yes | content bit for bit, name, mode, time stamp |
| WASM apps run by `wasmhost` | yes | exact: memory, globals, tables, key-value data, clock. Same input gives the same frames (section 5) |
| Open native windows | partly | the app is opened again at its place with its document. Scroll position, undo history and unsaved text are lost |
| App settings inside the home | yes | they are files |
| Files over 64 MiB, other drives, network shares | no | listed as "not covered"; a jump never changes or deletes them |
| Memory of native programs, running jobs | no | needs hibernate (r2031, not started: S3 does not resume on the HP, r434) |
| System, updates, installed apps, `/etc`, accounts | no | A/B kernel and `ota` own these. A jump must never bring back an old security hole |
| The outside world | no | sent mail stays sent, server sessions continue |
| Vault, passwords, keys, private windows | never recorded | section 8 |

The confirmation names what stays as it is, e.g. "3 large files are not covered and stay as they are".

## 2. What exists and what is reused

| Building block | Finding |
|---|---|
| `backup.fi` / `bstore` **[tree]** | Right idea, wrong store for this job. Chunks named by SHA-256, `end` line, sealing and the three classes are reused. The on-disk format is not: no change list, so every run reads and hashes the whole tree; at most 16,384 different chunks (64 MiB); nothing can be deleted from `PACK`; no `fsync`; restore truncates the live file in place |
| `fanotify` **[tree]** | Usable as the trigger, no kernel change. A mount/filesystem mark is kept as a path **subtree**, so one mark covers a home. Root only. Limits: 24 queued events, event paths cut at 111 octets, mark path 80 |
| `inotify` **[tree]** | Not usable: 24 watches, 16-octet names, no subtree |
| OFS journal **[tree]** | No cheap snapshots (docs/OFS-JOURNAL.md). `rename` is atomic, and both section 4 and section 6 rely on that |
| `win_list`, `win_info`, `win_thumb` (`fuiapp/hostwin.fi`) **[tree]** | Window list and scaled pictures exist, the task view uses them |
| Certus private windows **[tree]** | Exist (`G_PRIVAT`), but the window manager is not told that a window is private. Must be added before previews (P4) |
| fUi "Timeline" **[tree]** | `lib/fui/timeline.fi` and `appctl.timeline` are **animation keyframes**, not a control. fUi r371 is an open item about wheel and reordering in existing widgets, not a finished time slider. r2030 builds one from the fuiscene slider |
| ofs2 snapshots (r1893) | Later replaces the store below for files. The bus interface (section 9) stays, so the UI and `wasmhost` do not change |

**One store, not two.** The new record log becomes the only chunk store. `bstore` moves onto it right after r2028 and keeps the old
format read-only for existing sticks. A gate then forbids a second chunk index. Backup and timeline stay different products: a backup
lives on another disk and survives a dead one, the timeline does not.

## 3. Triggers

`timelined` (root service, one instance) holds one subtree mark per signed-in user who has switched the timeline on.

1. **On save.** `CLOSE_WRITE`, `MOVED_TO`, `DELETE`, then 2 s of quiet. First change at once; then at most once per minute per file,
   once per 5 minutes from 4 MiB up. The last change is never dropped.
2. **Every 5 minutes, only after a change:** window list, WASM snapshots, previews. Also before sleep, shutdown and every jump.
3. **Event queue overflow or a cut path:** compare size, mtime and inode of that directory (or home) with the last version. Contents
   are read only where these differ.
4. **First start:** one background pass stores the current files. Until a file is stored it is shown as "not covered yet".

Capture never blocks a save. It runs at idle priority, stops on low battery, and backs off while the disk is congested.

## 4. Storage format

`/timeline/<uid>/` (root, 0700, outside the home so it never records itself):

    seg.<n>      append-only records, sealed at 32 MiB
    seg.<n>.ix   sorted chunk names of a sealed segment (rebuildable)
    checkpoint   full file list at one version plus the segment position (written as a new file, then renamed)
    keys         one random key per segment

Record: `magic, type, codec, stored length, raw length, SHA-256 of the raw octets, payload`. Types: chunk, version, window state, app
state, preview, jump begin, jump end, commit. A **batch** is one append ending in a commit record, followed by one `fsync`. Everything
after the last commit is a torn write and is cut off at the next start.

- **Chunks:** content-defined cuts (gear hash, 4 to 64 KiB, average 8 KiB), deflate level 1 when it saves 10 % or more.
- **Version:** time, reason, and only the changed paths with mode, mtime, size and chunk names.
- **Sealing:** with the existing keyed scheme of `bsec`, one key per segment. Cost not measured yet.
- **Opening:** checkpoint plus the last segment. Verifying everything took 5.8 s for about 140 MiB **[host]**, too slow for a start.

**Limit and clean-up [plan].** Default limit 5 % of the disk, at least 2 and at most 20 GiB, adjustable. Recording also pauses while less
than 10 % of the disk is free. Kept: everything for 24 hours, one version per hour for 7 days, one per day for 30 days, then one per
week. Over the limit the oldest go first; "Now" of the last jump is kept for 7 days. Space comes back by copying the live chunks of the
emptiest segment, then unlinking it. At most one segment per idle period, so clean-up cannot flood the disk.

## 5. WASM snapshot

**The assumption holds**, with one condition: the snapshot is taken **between two events**. Then the WASM and host stacks are empty and
the state is complete:

| State | Handling |
|---|---|
| Linear memory | 4 KiB pages; only pages that differ from the last snapshot are stored |
| Mutable globals | value (16 octets, v128) |
| Tables | `wrt.Table` holds **host pointers**. Store function indices and translate back |
| `elem.drop` / `data.drop` | `Instanz.elem_n` / `data_n` |
| Key-value data (`/data/<id>/kv`) | same version as the memory, restored together |
| Clock | belongs to the snapshot and continues from there, otherwise timers jump |
| Window | size, place, scale. If these differ now, a normal resize follows the restore |
| GPU handles | not stored. The host drops them and calls `firn_web_gl_restored`, which fUi already has for a lost browser context **[tree, not tested]** |
| AOT code | not stored; rebuilt or taken from the cache by module hash |
| Random numbers | not replayed on purpose: repeating them could repeat keys |
| Network requests | end with an error the app already handles; not replayed |

A snapshot is valid only for the same module hash. After an app update the data files return, the memory does not, and the UI says so.
Limit 256 MiB of memory per app. Threads (shared memory) are refused in the first version.

**[host]** `notebook.wasm` in Node: 20.4 MiB memory; first snapshot 0.60 MiB, the next one 35 KiB (160 pages); copy and restore 37 to 119 ms each, depending on the load. All 10 frames after the jump had the
hashes of the first run, and "Now" came back exactly. Counter-proof: without a restore the frames differ. Software drawing only.

**Found on the way:** in this app, typing `abc` and then Backspace traps with "memory access out of bounds". It also happens in the unmodified
`tools/wasm/apphost.mjs` of the Firn repo, without any snapshot, with the committed build and with a fresh 0.1.5342 build. Browser and
`wasmhost` were not tried.

## 6. The jump, and a power cut in the middle

1. Ask apps to save and close; pause WASM apps between two events. If one refuses, stop and name it. Nothing has changed yet.
2. Capture everything still pending as "Now". No space for that: no jump.
3. Commit `jump begin {from, to}`.
4. For each differing file: check size, mtime and inode once more (changed since? capture again), write a temporary file beside it,
   `fsync`, `rename`. Then remove files that did not exist at the target; "Now" holds them.
5. Commit the new version and `jump end` **in one batch**.
6. Restore WASM apps, open native windows again.

History only grows: a jump adds a version and deletes none. After a power cut before step 3 nothing has happened. After step 3 the next
start **finishes** the jump before anyone signs in; every step depends only on the target, so repeating is safe.

**[host]** Killed at each of the 10 steps of a small jump: always the complete old or new state, and "Now" came back bit for bit. 120 torn
appends: the unfinished version is dropped, older ones are intact. A flipped bit is refused. SIGKILL keeps the host's page cache, so this
proves the **order** of the steps, not the disk. r2028 must repeat it with a hard QEMU kill.

## 7. Measurements and choice

All **[host]**: Linux, ext4, Node 18, load average 90 to 194, 23.12.2026. Octets and call counts are exact. Times are rough; CPU time is
steadier than wall time. **Nothing was measured inside OrientOS.**

**Assumed hour of work**, 266 saves in a 110 MiB home: text document 60 KiB (30 saves), office file 1.6 MiB with pictures (12), 12 source
files (90), 12 MiB picture project (8), 8 MiB mail database written in place (60 commits), 40 KiB app data (60), 5 new photos of 3 MiB,
one 25 MiB download. The applications write 163 MiB themselves.

| Approach | Store writes MiB/h | Store reads MiB/h | fsyncs | CPU ms/save |
|---|---:|---:|---:|---:|
| Control: full copy per save | 641.7 | 641.7 | 266 | 7.3 |
| A: today's backup format, run on every save | 1224.1 | 35,359 | 1064 | 747 |
| B: event, fixed 4 KiB | 80.9 | 641.7 | 266 | 16.8 |
| B2: B with deflate | 68.4 | 641.7 | 266 | 31.1 |
| C: event, content-defined 16 KiB, deflate | 55.9 | 641.7 | 266 | 24.0 |
| C2: C with 8 KiB | 51.5 | 641.7 | 266 | 27.2 |
| **D: C2 with the capture intervals of section 3** | **50.1** | **265.7** | **219** | **13.5** |

The real `bstore` would have refused this home (more than 64 MiB of different data); the prototype of A leaves that limit out.

**Choice: D.** Compared with A it writes 24 times less, reads 133 times less and does not depend on the size of the home. Content-defined
cuts win because office files shift everything behind an edit. Of the 50 MiB, 40 are the photos and the download, which do not compress;
the editing itself costs about 10 MiB per hour.

- **Space:** about 50 MiB per hour, 400 MiB per 8-hour day before thinning. The first pass stored 87 MiB for the 110 MiB home. WASM adds about 0.4 MiB per
  hour and app (12 snapshots of 35 KiB). Previews are an estimate: 60 pictures of 20 KiB, 1.2 MiB per hour.
- **Extra writes:** 50 MiB on top of 163 MiB, about 31 %. OFS writes data twice (journal), so on the disk that is about 104 MiB instead of
  50. **Calculated** from docs/OFS-JOURNAL.md section 6, not measured.
- **Jump:** 5, 30 and 60 minutes back and forward again changed 13, 21 and 23 files (up to about 65 MiB). Of twelve jumps in two runs
  eleven took 0.7 to 21 s, one took **67.7 s**. The spread does not follow the number of files and the shared disk was overloaded, so this is
  **no usable duration**.
  Goal for r2028: under 3 s for such a jump on an idle SSD, measured in OrientOS. The prototype syncs every file on its own; writing all
  temporary files first and syncing once is the obvious saving.

**Consequence for "the system hangs under heavy writing":** the timeline adds load to exactly that path. It must not be enabled on a
device before that fix has landed, and r2028 has to measure write load and save latency in OrientOS with the timeline on and off.

## 8. Privacy: hard rules

| | Rule | Proof |
|---|---|---|
| P1 | Only the user's home and the app's own WASM data are ever read. Everything else is out because it is not on the list: `/secrets`, `/device`, `/state`, `/etc` (Wi-Fi passwords, `shadow`), `/esp` | canary test |
| P2 | Never inside the home: `.certus` (logins, cookies, history), `.ssh`, `.gnupg`, `*.kdbx`, `*.pem`, `*.key`, and any file that starts like a vault or a private key, whatever its name. Browser profiles of other browsers likewise | canary test |
| P3 | The rules are compiled in. Users can add exclusions, never remove these | unit test |
| P4 | A private window appears nowhere: no preview, title, address or entry. It carries a window flag set by the app, and the picture call refuses it in the window manager, not in the timeline | colour test |
| P5 | A window with a focused password field, the vault, the lock and login screen, and consent dialogs give no preview | colour test |
| P6 | WASM apps can opt out (`timeline=no`). A password field in use postpones the snapshot; an app with the vault permission is never recorded | canary test |
| P7 | Previews have their own switch. Off also deletes the existing ones | store dump |
| P8 | Pause, delete a period, a file, an app or everything. Pause is visible in the tray | store dump |
| P9 | Every user has an own store and key. The caller's uid comes from the kernel. Nobody sees another user's timeline, root's own tools aside | two-user test |
| P10 | Nothing leaves the device: not in backups, sync, crash reports or telemetry | backup test |

**Canary test (gate, QEMU).** Put a different random 32-octet mark into every forbidden place, work for some minutes, capture and jump.
Then an **independent** reader (Python, not the Firn code) unpacks every record: no mark may appear, raw, as UTF-16 or as base64. A plain
`grep` would prove nothing, the records are packed and sealed. An allowed file carries a mark too and **must** be found.
**Colour test:** the private window is filled with a colour nothing else uses; no preview may contain it, a normal window's colour must.
**Counter-proof:** for each rule a build without that one line has to turn the gate red.

**Limits, said openly.** A password the user types into an ordinary text file is recorded like the file. Deleting removes the segment key and the
records, but an SSD may keep old blocks for a while. The system administrator can read a store.

**Several users.** A jump changes only the caller's files. `/data/<id>` is shared by all users today **[tree]**: app data is rewound only if
the files belong to the caller and no other user runs the app.

**Also found [tree]:** `bsec.class_of` lists `/etc/shadow` and VPN keys as secret, but not `/etc/wlan.conf`, `/etc/wlan.profiles`, `/etc/wlan.eap`,
`/etc/ssh` or `.certus`. A backup of these paths without a password would hold them in the clear. Both need one shared list.

## 9. Plan: three workers, no shared files

The table is the contract. Changing it needs a commit to this file first.

| Bus action (`timeline.*`) | Level | Meaning |
|---|---|---|
| `status`, `list(from, to, max)`, `changes(id)`, `preview(id, window)` | read | state; points in time; plain list `path, op, size before, size after`; one picture |
| `plan(to, scope)` | read | what a jump would change and what is not covered. Scope: `all`, `path:<p>`, `app:<id>` |
| `jump(to, scope)` | critical | returns the id of "Now"; progress as events |
| `pause`, `resume`, `delete(scope)`, `set(key, value)` | write | |

`jump` and `delete` are accepted only from the timeline window of the signed-in user; other apps are refused by their origin label. Large data
does not go over the bus: `wasmhost` streams a snapshot through the socket `/run/timeline.sock` as `app id, module hash, clock, globals,
tables, page numbers, pages`.

| | r2028 files | r2029 WASM | r2030 window |
|---|---|---|---|
| Owns | `lib/timeline/`, `kernel/user/timelined*`, `kernel/user/timelinectl.fi`, `tools/timeline/`, bus manifest | `kernel/user/wasmhost/wh_state.fi`, `wh_snapshot.fi`, small hooks in `wh_main.fi`; `tools/timelinewasm/` | `kernel/user/timeline/`, `fuiscene/fstimebar.fi`, settings page, the private-window flag (window manager and Certus), texts in `locale/`; `tools/timelineui/` |
| Works alone with | command line tool | `--snapshot-to=` / `--restore-from=` files | a fake service with fixed data |
| Waits for | nothing to build; the write-load fix before it runs on a device | r2022 (`/bin/wasmhost` in the image) | nothing |

**r2028 is done when:** versions appear without user action; a file, a folder and the home return bit for bit; 100 hard QEMU kills during capture, jump and
clean-up leave the old or the new state and lose nothing saved before; the limit holds under constant writing; the canary test and its
counter-proofs pass; extra writes and save latency are measured in OrientOS.
**r2029 is done when:** the same input after a jump gives the same frame hashes in `wasmhost`, in the same process and after a restart, in software and on
the GPU path; "Now" continues exactly; an updated module is refused with a clear message; memory growth and tables are covered by a probe app.
**r2030 is done when:** the slider works with mouse, touch and keyboard (arrows, Page Up/Down, Home/End, Enter, Escape) and speaks its value ("today 14:05,
Report.txt changed"); every point has a plain sentence; previews can be off; light and dark at 100, 150 and 200 % pass; the plan is shown before
every jump and "Back to now" is one press away.

**Parallel?** r2028 and r2030 can start now. r2029 can start with the state code in new files and hooks into `wasmhost` once r2022 has landed.
The three meet in one short final step: real service instead of the fake, then the full test on a device.

## 10. Open product questions (defaults are set, none blocks the work)

1. Space limit: 5 % of the disk, 2 to 20 GiB?
2. Record the Downloads folder? Default yes, up to 64 MiB per file. In the assumed hour it is half of the space.
3. Previews on or off when the timeline is switched on? Default off.
