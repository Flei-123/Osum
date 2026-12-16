# QA-DELL-DURCHKLICK -- every app, one photo per step, one protocol

Tool: `tools/qa/dell_walk.sh` (+ `tools/qa/dell_walk.py`). Two modes, one app table.

| mode | machine | how it clicks | evidence |
|---|---|---|---|
| `vm` | QEMU/KVM, stick machine (`tools/design/eh6.sh`), 3440x1440 | QEMU monitor through `tools/design/drive.py` (rectangles the programs report on the serial line) | serial log cut per step, screenshots compared pixel by pixel |
| `echt` | the real Dell (`osum-a4206b26eb96`) | bridge jobs `input` (scan codes, mouse) on the local bridge server | PNG photo job, `ps`, `log -l warn`, `/var/log/jarvisd.log` |

The VM run finds what is reproducible. The real run finds the rest. The protocol keeps the two apart:
scope `VM` = fix it in the repo and re-run in the VM; `DELL` = only seen on the machine; the section
"Only on the real Dell" lists what a VM can never say OK to (keyboard, I219 net, EDID, GPU, sound, USB, power).

## The app list

Derived from `assets/apps/*.osp` (what the start menu shows) plus the three taskbar fields.
`bash tools/qa/dell_walk.sh list` prints it.

Started: Settings, File Explorer, Terminal (twice), Editor (`edit`), Editor+ (`nedit`), Task Manager,
PDF-Betrachter, Programme (Store), Papierkorb, Widgets, Certus; taskbar: network field (control
centre), clock, notification bell. **Not started on purpose:** the installer (it partitions disks) and
the launcher (it is the menu itself).

Per app: photo before -> start menu open -> search text typed -> Return -> window open (photo) -> app
specific action (type, Ctrl+N dialog, Tab, wait 5-8 s) -> maximise (photo) -> restore -> drag the title
bar (photo) -> close button (photo). A step that changes nothing on the screen counts as not done.

## VM mode (what JARVIS runs on the server)

```
/root/jarvis/bin/heavy bash tools/qa/dell_walk.sh vm /tmp/dwalk        # all apps, ~25 min
/root/jarvis/bin/heavy bash tools/qa/dell_walk.sh vm /tmp/dwalk --apps settings,taskmgr
python3 tools/qa/dell_walk.py eval /tmp/dwalk --runner /tmp/dwalk/run  # judge a run again
```

Result: `/tmp/dwalk/protokoll.md|json`, `/tmp/dwalk/fotos/*.png`, the serial log in `/tmp/dwalk/run/serial.txt`.
Exit code 0 = every app OK. Remove the directory afterwards (`rm -rf /tmp/dwalk /tmp/dwalk-build`).

## Real Dell -- step by step (JARVIS / the control room)

1. **Is the device online?** `list_devices` (OrientOS device `osum-a4206b26eb96`), or
   `curl -H "X-Bruecke-Verwalter: $(cat /srv/bruecke/verwalter.key)" localhost:8090/bruecke/geraete`
   -> `"verbunden": true`. Offline: stop here. Do not queue jobs (they expire after 15 min and then run
   on a machine nobody watches).
2. **Permissions on the Dell** (`/etc/jarvis/permissions.conf`): `screenshot = yes`, `input = yes`
   (worker D1 sets it for the Boss's Dell), `commands = yes` with `/bin/ps`, `/bin/log`, `/bin/kill` in the
   allow list. Without `input = yes` every job is refused with "`input = no`" -- then only photos work.
3. **Baseline photo + process list** (`photo`, `command /bin/ps`). Write down the pid list. The screen
   must show the desktop with the taskbar; if a lock screen or the login stands there, stop.
4. **Run:** `python3 tools/qa/dell_walk.py echt /tmp/dwalk-echt` (or `bash tools/qa/dell_walk.sh echt ...`).
   It re-checks step 1 itself and sends nothing when the device is offline. `--dry` prints the jobs only.
   Per app (r547, repaired after the first real run on 11.10.2026):
   - **Permit before EVERY photo:** the Dell allows ONE photo per `/bin/jarvisctl screenshot` (60 s). `Bruecke.photo`
     sends that `command` job first, every single time.
   - **Recognise the app by a NEW PID:** apps show as `-` in `ps` (the bundle's `start`), only the Terminal is `sh`, the
     task manager calls them `start`. The script diffs two `ps` listings and ignores `ps/log/kill/...` themselves.
   - Photo -> click start (24, H-20) -> scan codes of the search word -> Return -> wait 10 s -> photo -> `ps` diff ->
     `log -l warn -n 40`.
   - **Window steps** (maximise, restore, drag by the title bar, close with X): the window rect comes from the PHOTO
     (`window_rect`: bounding box of what changed between the "before" and the "open" photo), the buttons sit
     24 / 70 px from its right edge and 16 px below its top edge -- no fixed Y per window (the 1024x768 Dell puts every
     window somewhere else). Each step is judged on the next photo: maximise = box >= 90 % of the screen, restore = box
     back near the old one, drag = box moved >= 30 px, X = process gone or screen like before.
   - Then `kill <new pid>` for whatever is left (kill closes the window) -> photo `*-8-zu.png`.
   - Three terminals (`terminal`, `terminal2`, `terminal3`): the first start that makes no window (r543) shows as
     "no new process / the screen did not change".
   - Protocol: OK / FEHLER per app, the step results in the reason text and in `protokoll.json` (`info.steps`).
5. **Photo per step:** the PNGs land in `fotos/`. JARVIS looks at the `*-2-offen.png` of each failed app
   (`view_image`) before writing the verdict; the pixel diff only says "something changed".
6. **Protocol:** `protokoll.md` (OK/FEHLER per app, scope DELL). Copy findings into the roadmap; findings that
   reproduce with `vm --apps <id>` are fixed in the repo, the rest stay "only Dell".
7. **Manual extras the script cannot do** (ask the Boss or do them with `computer`/photos): plug a USB stick,
   unplug the network cable and replug (I219 link), type with AltGr (`@`, `{`), play a sound, close the lid.

### Emergency stop (Not-Aus)

- Hard stop of the run: `Ctrl+C` on the script, or `kill` the python process; queued jobs expire after 120 s
  (`ttl_s`) on their own.
- On the Dell: set `input = no` in `/etc/jarvis/permissions.conf` or press the "Bridge off" switch in
  Settings -> Bridge tab (it writes `input = no` and `screenshot = no`; the helper re-reads the list before
  every job). Last resort: the power button / unplug the network.
- Block the device at the server: `POST /bruecke/koppeln` with the lock action (`dieses Geraet ist gesperrt`).

### Abort conditions (the script stops by itself)

- device offline, or the first photo job fails (no `screenshot`), or `input = no`;
- 4 apps in a row FEHLER (the machine is probably hung or a dialog blocks the screen);
- a photo shows the lock screen / login / a black screen (check by eye at the first failure);
- JARVIS aborts manually when `log -l warn` shows a panic line, when the Dell stops answering `ps` for two jobs,
  or when the Boss asks.

## What the protocol cannot judge

"OK" means: the launcher started the bundle, the screen changed, no crash line, the window closed. It does
not mean the app is correct inside. Look at the photos of Settings, Explorer and Terminal by eye.

## Findings

See the section "Findings of the first VM run" below (filled in by the run of 10.10.2026).

## Run log (10.10.2026, VM, stages)
- Stages of 1-4 apps (`--apps a,b`) over `/root/jarvis/bin/heavy`; a full run is too long under load.
- **Explorer: OK** (1/1) after the `table_icon_y` saturating-subtraction fix (6fd00d28). Gates after it: explorer2 49/0, a11y 58/0, softui 24/0, wm 110/0 (one run showed 109/1 on the timing check "Faktor mal 100: 253 < 500" under load; the rerun was 110/0).
- **`elf: refused, reason 1 no such file` at boot** = the walk image has no `/bin/jarvisd` (the desktop starts it). VM artefact, the judge now drops exactly that pair (`JARVISD_PAIR`).
- **Settings**: its "no bus" line was real: the walk image had no broker. `eh6.sh` now adds `/etc/orientbus/policy`, schema and action manifests when `orientbus` is built, and the walk builds `orientbus act axd`: `settings: lock via bus value=300`. Still one refusal from Settings (`elf: refused ... no such file` right after `settings: ready`): most likely `/bin/konto` (account helper, `settings.fi` lines 3877/3998) -- not in the walk image yet (OPEN, VM-only).
- **Terminal**: NOT a threshold problem. The first command typed into a fresh Terminal (bundle `/apps/terminal.osp/start`) fails with `elf: refused, reason 1` / `sh: cannot run ls -> -2`; later commands (`/bin/ls`, `ls /bin`) run (checked in a second VM run). Roadmap r537. Terminal2 = known multi-terminal work (r528-r530, other worker).
- Stage runs for editor, nedit, taskmgr, pdfview and store, trashbin, widgets, certus were still running at the end of the session (see the report); tray fields not walked.
