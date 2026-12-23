# Linux apps on OrientOS: matrix

Measured 22.11.2026 in QEMU KVM (1 vCPU, wayd, Alpine 3.24 musl root, ArtCraft glibc releases). Gates: `tools/linuxapps/guiapps-gate.sh` (GUI), `tools/linuxapps/artcraft-gate.sh` (ArtCraft), `tools/linuxapps/apps-gate.sh` (CLI tools), `tools/linuxapps/gate.sh` (Firefox).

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
| LightCraft | 0.23.0 | yes | yes | not reached | not reached | 401 | starts (welcome wizard) |
| MaterialCraft | 0.5.0 | yes | yes | yes | not reached | 476 | usable |
| PdfCraft | 0.23.2 | yes | yes | yes | not reached | 321 | usable |
| PhotoCraft | 0.24.6 | yes | yes | yes | not reached | 238 | usable (reports "switched to CPU rendering") |
| SoundCraft | 0.21.0 | yes | yes | yes | yes | 148 | usable (own dialogs, "Browse" opens the picker; no sound tested) |
| StencilCraft | 0.1.0 | yes | yes | not reached | not reached | 126 | broken: panics after input, exit 101 (`ui-contract/src/runtime/memory.rs:840`, inside the app) |
| TextureCraft | 0.7.4 | yes | no | yes | not reached | 297 | usable (3D paint on llvmpipe, painting not tested) |
| VectorCraft | 0.27.0 | yes | yes | yes | not reached | 261 | usable |
| WordCraft | 0.21.0 | yes | no | yes | not reached | 132 | usable (start screen) |

### Trademark terms (read 23.12.2026, redistribution)

The code is MIT OR Apache-2.0; the "ArtCraft" name, wordmark and "A" mark are not. `NOTICE` of the launcher: "They are NOT open source and are NOT covered by the MIT or Apache-2.0 license above." The brand licence shipped with the apps (`docs/brand/LICENSE-brand.txt`, quoted from the AniCraft copy) permits the marks only "as part of copies of this repository" and "within AniCraft itself, its documentation and its official builds", and requires that "Neither the marks nor the ArtCraft name appear in the name, logo, icon, domain, social media handle, app-store listing, advertising or marketing of anything other than AniCraft." For forks: "you must remove the ArtCraft Marks from it (or replace them with your own) and must not call it ArtCraft or present it as an ArtCraft product."

What this means for our packages: they carry the unmodified official `.deb` payload (marks stay inside the app), and titles, summaries and icons of the store entries never use the name or the mark (the launcher is listed as "Craft Launcher"; `lxstore/test_debpkgs.py` enforces it). Publishing to the live store still needs the owner's decision.

## Other

| app | state | evidence |
|---|---|---|
| Firefox | QEMU green (F3-F8); HP start hangs the device (r4) | gate.sh, reports 22.11. |
| GTK4 hello / glib | 16/3 | tools/gtk/run.sh |
| Wine notepad | red (E2) | r15, wine-gate.sh |
| CLI tools (busybox, bash, python, git, gcc, node, perl, ruby, php, nginx, redis, ffmpeg, vim, htop, ...) | 134 probes, 3 expected red (ip-link, unshare-user, bwrap-run) | apps-gate.sh, apps-expected-red.txt |

## Store packages

Generic packaging toolchain (r431, host part done): registry `tools/linuxapps/store-apps.tsv` (foot, mousepad, galculator, zathura, mpv; category and icon key from `tools/svg/apps.tsv`), builder `tools/linuxapps/lxstore/mkpkgs.py` (apk closure from a prepared Alpine root, shared packages go into the `linuxrt` opk, each app gets a small opk with `braucht=linuxrt`, store.meta, symbol, payload parts + manifest), gate `tools/linuxapps/lxstore/run.sh` 10/0. Measured payload (raw): linuxrt 54 MB, foot 5, mousepad 16, galculator 1, zathura 13, mpv 382 MB. On-device launcher: `lxapp <name> install|get|start|stop|status` (`kernel/user/lxapp.fi`, reads `/apps/<name>.osp/lx.app` and `lx.manifest`, reuses the xfx modules through `xfxpath.select_app`; `stored` stages the runtime and the app payload after `opk`). Gate `tools/lxapp/run.sh` 36/0 (stub app, parts, sha, runtime dependency, session user). Open: signing + feed publish + catalog entries, mpv (382 MB) left out, removal of the extracted payload.


Only Firefox has a store package (`tools/xfx/mkstore.py`, `xfx` is hard wired to firefox). A generic Linux-app package (shared runtime opk + one small opk per app, category and icon from the registry) is roadmap r431.
