# Linux apps on OrientOS: matrix

Measured in QEMU KVM (1 vCPU, wayd); each section names its date and guest root. Gates: `tools/linuxapps/guiapps-gate.sh` (GUI), `tools/linuxapps/deskapps/gate.sh` (LibreOffice and Craft apps with file dialogs), `tools/linuxapps/lxstore/gate/run.sh` (store install/removal), `tools/linuxapps/artcraft-gate.sh` (Craft command line tools), `tools/linuxapps/apps-gate.sh` (CLI tools), `tools/linuxapps/gate.sh` (Firefox).

Columns: starts / window visible (wayd window line) / input (typed keys change the window) / cause / effort.

## GUI apps (guiapps.conf, one boot, apps started one after another)

| app | toolkit | starts | window | input | cause of failure | effort |
|---|---|---|---|---|---|---|
| foot | wayland | yes | yes | yes (foot.sh 12/0) | none | - |
| mousepad | gtk3 | yes | yes | yes | one #GP user fault in a library thread (rip base+0x9cba, window stays); GTK icon-theme pixbuf warning | M |
| galculator | gtk3 | yes | yes | not seen in pixels | icon pixbuf warning | S |
| zathura (+poppler) | gtk3 | yes | yes | not seen in pixels | icon pixbuf warning | S |
| xarchiver | gtk3 | no | no | no | abort rc=134: gdk-pixbuf 2.44 loads through glycin and the guest has no /usr/share/glycin-loaders conf.d ("No image loaders are configured"); tree added to guiapps-trees.txt, re-test after the next prep | S |
| imv (imv-wayland) | wayland | yes | yes | yes | none (wayd survives killed clients, windows of gone clients are closed; gate green) | - |
| mpv --vo=wlshm | wayland | yes | yes | yes | none (testsrc plays) | - |
| lximage-qt | qt6 | yes (starts, exits rc=0 after ~1 s) | no | no | silent clean exit without window, no log; Qt wayland plugin loads (it needs qt6-qtwayland); cause open | M |
| weston-simple-shm | wayland | yes | yes | yes | none | - |
| weston-editor | wayland | yes | no | no | text-input manager v1 now served; client dies rc=139 with a NULL deref (cr2=0x8) right after the binds, cause open | M |

## ArtCraft (storytold, MIT OR Apache-2.0, name/logo trademarked)

Measured 23.12.2026 in QEMU KVM, glibc runtime `runtime-glibc-debian13`, software GL (Mesa llvmpipe), current upstream `.deb` releases. None of the apps tested so far needs a GPU. "input" = typed keys change the window on the screen the app starts with; "no" there means that screen has no text field. "open"/"save" = the OrientOS file dialog appeared through rfd's zenity fallback after ctrl-o / ctrl-s. RAM = drop of MemAvailable while the app runs.

| app | version | starts, draws | input | open | save | RAM MB | state |
|---|---|---|---|---|---|---|---|
| AniCraft | 0.3.0 | yes | yes | yes | yes | 221 | usable |
| CADCraft | 0.22.1 | yes | yes | yes | yes | 165 | usable |
| Craft Anything | 0.7.0 | yes | no | not reached | not reached | 125 | starts (setup wizard) |
| DeckCraft | 0.20.0 | yes | yes | yes | not reached | 109 | usable |
| DesignCraft | 0.23.0 | yes | no | not reached | yes | 142 | usable |
| EffectCraft | 0.27.0 | yes | yes | yes | yes | 252 | usable |
| FigCraft | 0.21.0 | yes | no | not reached | not reached | 184 | starts (start screen) |
| FilmCraft | 0.21.1 | yes | yes | yes | yes | 154 | usable |
| GridCraft | 0.20.0 | yes | yes | yes | yes (file written and found) | 234 | usable |
| LightCraft | 0.23.0 | yes | yes | not reached | not reached | 401 | starts (welcome wizard) |
| MaterialCraft | 0.5.0 | yes | yes | yes | not reached | 476 | usable |
| PdfCraft | 0.23.2 | yes | yes | yes | not reached | 321 | usable |
| PhotoCraft | 0.24.6 | yes | yes | yes | not reached | 238 | usable (reports "switched to CPU rendering") |
| SoundCraft | 0.21.0 | yes | yes | yes | yes | 148 | usable (own dialogs, "Browse" opens the picker; no sound tested) |
| StencilCraft | 0.1.0 | yes | yes | not reached | not reached | 126 | broken: panics after input, exit 101 (`ui-contract/src/runtime/memory.rs:840`, inside the app) |
| TextureCraft | 0.7.4 | yes | no | yes | not reached | 297 | usable (3D paint on llvmpipe, painting not tested) |
| VectorCraft | 0.27.0 | yes | yes | yes | not reached | 261 | usable |
| WordCraft | 0.21.0 | yes | no | yes | not reached | 132 | usable (start screen) |
| Craft Launcher | 0.21.1 | yes | mouse | - | - | not measured | usable with network: installed AniCraft from GitHub and opened it; without network it aborts (`free(): invalid pointer`, rc 134) |

## Everyday programs (state on 28.12.2026)

"ok" = seen in a QEMU run; "untested" = not measured, not a claim in either direction. Columns: installs from the store, starts, input, open, save, closes cleanly, starts a second time. None of the builder packages below is in the live store (only Firefox is, not measured in this round).

| program | install | start | input | open | save | close | 2nd start | evidence |
|---|---|---|---|---|---|---|---|---|
| LibreOffice Writer | ok (29.12.) | ok | ok | untested | ok (`.docx`, opened on the host, typed text in it) | untested | untested | 29.12., `deskapps` |
| LibreOffice Calc | ok (23.12.) | ok (23.12.) | ok (23.12.) | ok (23.12., dialog lists files) | ok (23.12., `.ods`) | untested | untested | 23.12. |
| LibreOffice Impress | ok (29.12.) | ok (editor after the template chooser) | ok (keys change the window) | untested | untested | untested | untested | 29.12., `deskapps` |
| GridCraft (spreadsheet) | ok (23.12.) | ok | ok | ok | ok | ok | untested | 23.12. |
| PdfCraft (PDF reader) | untested | ok | ok | ok (dialog) | untested | untested | untested | 23.12. |
| mpv | untested | ok | ok | untested | - | untested | untested | GUI apps table below |
| zathura (PDF) | untested | ok | not seen | untested | - | untested | untested | GUI apps table below |
| xarchiver (archiver) | untested | broken at last run, fix not re-tested | - | - | - | - | - | GUI apps table below |
| GIMP / Krita, Inkscape, Thunderbird, VS Code / VSCodium, Electron chat, VLC | untested | untested | untested | untested | untested | untested | untested | no run (VSCodium needs `--no-sandbox`) |

Measured 31.12.2026 in QEMU (`lxstore/gate` with `LXDEB_APPS=libreoffice` 10/0: install through the store, start, stop, removal; `deskapps`: Writer `.docx` and Impress ok, GridCraft's save left no file in this run; `deskappshare` 6/0: LibreOffice keeps running while a second app starts and stops).

### Blender (31.12.2026, QEMU): does not start yet

* Debian 13 `blender` is built for X11 only (`GHOST: failed to initialize display for back-end(s): ['X11']` without Xwayland). Its set also needs `libavcodec61` and `libjack-jackd2-0` (excluded from the glibc runtime) and the `libblas`/`liblapack` alternatives links.
* The official blender.org 4.3.2 build is refused by the ELF loader: `elf: refused, reason 15 outside the user region`. It is a non-PIE binary at 0x400000 with about 180 MiB in memory; the low window ends at 0x4000000 at most (`kernel/sched/proc/proclow.fi`).

* Missing before Blender can be tried for real: an X server for the session (Xwayland) wired into `runtime-x11`, or the kernel change for large non-PIE binaries.

Harness notes: on a loaded host the LibreOffice window can take longer than the probe waits, so keys are lost (raise the wait column, here 420 s) and the boot self-tests may end the run early (`GUIAPPS_KARGS="nosched noproc nofs"`).

Messages in Firefox's log that are harmless: `CanCreateUserNamespace() clone() failure: EINVAL` (same answer as a Linux kernel without user namespaces, Firefox then runs without that sandbox layer) and dbus-daemon `Failed to set fd limit to 65536` (the hard limit here is 4096, `ksproc.MAX_FD`).

## LibreOffice 25.2.3 (Debian 13, gtk3 backend)

Measured 23.12.2026 on the same runtime, on a heavily loaded host (start times are upper bounds). "Start" = seconds until the window appears (two runs for Writer). The GTK file dialog of LibreOffice is used, not the OrientOS picker.

| program | start s | type | save | reopen, close | RAM MB | state |
|---|---|---|---|---|---|---|
| Writer | 46-65 | yes | `.odt` yes; `.docx`: crash after "Confirm File Format" | not verified in the guest | 322 | usable for `.odt`, broken for save as `.docx` |
| Calc | 29 (after Writer) | yes | `.ods` yes, open dialog lists files | not verified in the guest | 102 (after Writer) | usable |
| Impress | no window | - | - | - | - | broken: SEGV before the window |

Start is not reliable: in a third run at a host load above 150, Writer aborted with an uncaught `RuntimeException` before its window and Calc showed no window within 220 s. Writer started in the two other runs, Calc in one of two.

Update 28.12.2026 (main 47f078ec4, one run each): Writer saved `/root/probe1.docx` after "Confirm File Format" without a crash, and Impress reached its window. The cause of the earlier crashes was never identified, so treat this as "not seen again", not as fixed; the start under load has not been re-measured.

Update 31.12.2026 (`tools/linuxapps/deskapps/gate.sh`, one run): Writer saved a `.docx` through its dialog that the host reads back (5043 bytes, contains the typed sentence) and Impress was running with its window. This used the Debian set, not the Store package; `lxdebstore` (`LXDEB_APPS=libreoffice`) proves that the Store package installs and starts.

The crashes of 23.12.: both SEGV crashes are in `libuno_cppuhelpergcc3.so.3` (NULL or garbage pointer in a multithreaded process). The same guest root on a Linux kernel (chroot under Xvfb) saves `.docx` and opens Impress, so this is a kernel-side gap, not a packaging gap.

### Trademark terms (read 23.12.2026, redistribution)

The code is MIT OR Apache-2.0; the "ArtCraft" name, wordmark and "A" mark are not. `NOTICE` of the launcher: "They are NOT open source and are NOT covered by the MIT or Apache-2.0 license above." The brand licence shipped with the apps (`docs/brand/LICENSE-brand.txt`, quoted from the AniCraft copy) permits the marks only "as part of copies of this repository" and "within AniCraft itself, its documentation and its official builds", and requires that "Neither the marks nor the ArtCraft name appear in the name, logo, icon, domain, social media handle, app-store listing, advertising or marketing of anything other than AniCraft." For forks: "you must remove the ArtCraft Marks from it (or replace them with your own) and must not call it ArtCraft or present it as an ArtCraft product."

What this means for our packages: they carry the unmodified official `.deb` payload (marks stay inside the app), and titles, summaries and icons of the store entries never use the name or the mark (the launcher is listed as "Craft Launcher"; `lxstore/test_debpkgs.py` enforces it). Publishing to the live store still needs the owner's decision.

## Other

| app | state | evidence |
|---|---|---|
| Firefox | QEMU green (F3-F8); HP start hangs the device (r4) | gate.sh, reports 22.11. |
| GTK4 hello / glib | 16/3 | tools/gtk/run.sh |
| Wine notepad | works except Alt+F4 (31.12.) | r60, wine-notepad.sh |
| CLI tools (busybox, bash, python, git, gcc, node, perl, ruby, php, nginx, redis, ffmpeg, vim, htop, ...) | 134 probes, 3 expected red (ip-link, unshare-user, bwrap-run) | apps-gate.sh, apps-expected-red.txt |

## Store packages

Two builders under `tools/linuxapps/lxstore/`, both with a small opk per app and a shared runtime opk:

* `mkpkgs.py`: musl apps from a prepared Alpine root (`store-apps.tsv`: foot, mousepad, galculator, zathura, mpv; shared libraries in `linuxrt`).
* `mkdebpkgs.py`: glibc apps (`deb-apps.tsv`: LibreOffice and the Craft apps) on `runtime-glibc-debian13`, from pinned Debian sets (`sets/`) or unmodified upstream `.deb` releases.

Gates: `lxstore/run.sh` (host, 13/0) and `lxstore/gate/run.sh` (`lxdebstore`, QEMU, 17/0 on 23.12.2026: GridCraft and LibreOffice install with the runtime, keep running, stop and are removed, the runtime survives; that guest has no window manager, windows are proven by `deskapps`, 3/0). On-device launcher: `lxapp <name> install|get|start|stop|status` (`kernel/user/lxapp.fi`). Nothing from these builders is published to the live store.
