# UI system — the single design spec (owner: UI system owner, 08.11.2026)

One look everywhere. Every visible element (card, toast, notification, dialog, popup, flyout,
list row, button, icon, tray chip, taskbar preview, toggle, slider) comes from ONE component file
and takes its colours from palette ROLES. No per-place drawing code, no colour literals.
A new variant extends the component; it never copies it.

Related detail docs (they stay valid, this file wins on conflict):
`docs/DESIGN-TOKENS.md` (numbers), `docs/FUI-CONTROLS.md` (scene controls),
`docs/ui/dialog-api.md` (system dialogs), `docs/ICONS.md` (icon font), `docs/TRAY.md` (tray model).

## 1. Tokens

Source of truth for numbers: `lib/fui/tokens.fi` (integers only, kernel + app profile).
Lengths are points at scale 1; the token functions multiply by the scale `s` (1 or 2). Never multiply twice.

| group | tokens | value at scale 1 (scale 2 = x2) |
|---|---|---|
| radius | `R_SMALL` / `R_MEDIUM` / `R_LARGE` / `R_FULL` | 4 / **8** / 8 / pill. Default for everything = **8** (button, field, row, card, popup, dialog, window corner) |
| spacing | `SP_1`..`SP_6` | 4 / 8 / 12 / 16 / 24 / 32 |
| type | `T_CAPTION` / `T_BODY` / `T_STRONG` / `T_TITLE` / `T_DISPLAY` | 12 / 15 / 15 / 18 / 24 px |
| icon | `I_INLINE` / `I_ROW` / `I_TRAY` / `I_BAR` / `I_TILE` / `I_HERO` via `tokens.icon_px(role, s)` | 16 / 16 / 20 / 24 / 32 / 48 px |
| elevation | `E_LOW` / `E_MID` / `E_HIGH` | card at rest / popup, flyout, toast / dialog |
| motion | `D_FAST` / `D_NORMAL` / `D_SLOW` | 100 / 160 / 300 ms |
| states | `ST_NORMAL` / `ST_HOVER` / `ST_PRESS` / `ST_FOCUS` / `ST_OFF` | one answer via `tokens.state_fill` |

### Palette roles (light + dark)

Colours are ROLES resolved at run time from the system theme (light/dark/contrast + user accent).
There are three role namespaces today; they map onto each other and must not grow:

| meaning | scene code (`fuiscene.R_*`, `role_col`) | theme code (`uitheme.theme(T_*)`) | tokens neutral |
|---|---|---|---|
| window / page base | `R_SURFACE` | `T_BG` | `N_BASE` |
| card, popup, flyout, toast, dialog body | `R_SURFACE` raised (`theme.Colors.surface_raised`) | `T_MENU` / `T_DLG` / `T_PANEL` | `N_RAISED` |
| field | `R_FIELD` | `T_ENTRY` | `N_FIELD` |
| stroke / outline | `R_BORDER` | `T_LINE` | `N_STROKE` |
| text | `R_TEXT` | `T_FG` | `N_TEXT` |
| secondary text | `R_MUTED` | `T_DIM` | `N_MUTED` |
| accent fill | `R_ACCENT` | `T_ACCENT` / `T_SEL` | `acc_*` derived |
| text on accent | `R_ONFILL` | `T_SELFG` | `acc_on` |
| status | `R_SUCCESS` / `R_WARN` / `R_ERR` | (status binds in `uitheme/thdark.fi`) | - |

Dark values live in `kernel/user/uitheme/thdark.fi` (only allowed literal file, skipped by the palette ratchet).
Source of the dark values: `assets/palette/dark.tsv` (edit there, then `python3 tools/palette/gen.py write`).
Win11 neutrals: dark base `#202020`, card `#2B2B2B`, row hover `#323232`, secondary button `#383838`, accent `#60CDFF`
with black on-accent; light base `#F3F3F3`, cards white, accent `#0067C0` with white on-accent (ramp:
`assets/palette/primitives.tsv`, `assets/schemes/day.scheme`). Strokes are hairlines (`#363636` dark, `#DCDCDC` light).
The legacy `T_SELFG` is the text ON the accent fill (pair it with `T_ACCENT`); the text on a selected row is
`S_ON_SELECTION`. Glass (`K_LAYER`, subtle tint) is ~84% opaque; `uiplate` shadows stack to ~22% at the edge.
Contrast rules: text >= 4.5:1, UI strokes >= 3:1 (checked by `tools/tokens/run.sh`, `tools/palette/run.sh`).

### Scale

Scale 1 and 2 only. Every component takes points and converts once (`fuiscene.sp`, `tokens.space`,
`tokens.radius`). Gates check both scales (`res=1920x1080 uiscale=2`).

## 2. Components — one implementation file each

"Canonical" = the only file allowed to contain the drawing code. "Migrate" = duplicates that must
move onto the canonical file (tracked by `tools/uicheck`, ratchet only shrinks).
"Owner" = worker currently changing it; others only consume its API.

| component | canonical file (API) | duplicates to migrate | owner |
|---|---|---|---|
| surface plate (shared base of card / popup / flyout / toast / dialog: fill + 1-pt stroke + radius 8 + elevation) | `kernel/user/uikit/uisurface.fi` (`uisurface.paint(kind, x, y, w, h)`, kind registry) | `barpop.plate`, `traypop.plate/ringp`, `fsdraw.draw_card/draw_card_soft/draw_layer`, `taskbar/tbhover.hover_plate/pill`, `qsmedia`, `calpop`, `signin`, `store`, `taskmgr`, `settings/set*` round-rect plates | UI system owner |
| card / notification card | scene: `fuiscene.card` / `card_soft` (fsdraw) on top of `uisurface` kind `CARD` | `notifc.fi` card layout, `barpop.toast_draw` | w-notify-unify |
| toast | `barpop.toast_show` (kind `TOAST`) | `taskbar/tbpopup.toast_*` | w-notify-unify |
| system dialog / confirm (UAC-like, above all windows) | `kernel/ui/wm/wmtrust.fi` drawn by the window server; API `kernel/user/dialog.fi` + `consent.fi` | `busy.alert/confirm`, ad-hoc confirm windows in installer / ota / explorer | w-settings-win11-confirm |
| app-modal dialog (inside one window) | `fuiscene.dialog_open/dialog_entry` (fsctl) on `uisurface` kind `DIALOG` | `wlib` dialogs | w-settings-win11-confirm |
| popup / flyout (tooltip, menu, tray flyout, quick settings, calendar) | `kernel/user/uikit/uiflyout.fi` (placement + plate) using `uisurface` kind `FLYOUT` / `TIP`; menus `menu.fi` over `fuiscene.menu_open` | `traypop.fi` own painter plates, `calpop.fi`, `qs.fi`, `qsmedia.fi`, `barpop.tip_draw` | net flyout: w-net-flyout; tray: w-tray-icons; rest: UI system owner |
| list row | scene: `fuiscene.table` (fsdraw `draw_ct`) ; long lists `rowlist.fi` (pane + window) | `navview.fi`, `store.fi`, `taskmgr.fi`, `disks.fi` hand-drawn rows | UI system owner |
| button | `fuiscene.button` / `button_main` / `icon_button` (fsdraw `draw_btn_plate`) | `wlib` buttons, `fuib.rrect` buttons, `taskbar/tbhover.button` | UI system owner |
| toggle / slider / segmented / check | `fuiscene.toggle` / `slider` / `segmented` / `check` (fsdraw `draw_toggle`, fsctl) | settings pages drawing own switches | w-settings-win11-confirm |
| icon set (shell symbols) | icon font `lib/icons.fi` + `assets/icons/icons.list` (glyph takes text colour); app icons `assets/apps/*/symbol.svg` (hand-built, `assets/icons/app/*.svg`, spec `docs/APP-ICONS.md`) via `lib/appicon.fi` | `traypop.net_glyph/wlan_glyph/badge/slash` vector glyphs, `symvar.fi` | w-tray-icons |
| tray chip | `lib/fui/tray.fi` (model) + taskbar paint in `taskbar/tbpaint.fi` | `traypop` chips | w-tray-icons |
| taskbar preview | `taskbar/tbhover.preview_*` (only place) on `uisurface` kind `FLYOUT` | - | w-taskbar-preview-ram |
| window chrome (frame, title, buttons, shadow) | `kernel/ui/wm/wmchrome.fi`, `wmshadow.fi` | - | (stable) |

## 2a. Shared component API (`kernel/user/uikit/`, landed)

| module | API | notes |
|---|---|---|
| `uikit/uiplate.fi` (pure: painter + tokens, host-testable) | kinds `K_CARD`, `K_FLYOUT`, `K_TIP`, `K_TOAST`, `K_DIALOG`, `K_CHIP` (`KIND_COUNT`); `paint(z, kind, x, y, w, h, s, fill, stroke)`, `paint_window(z, x, y, w, h, server_r, fill, stroke)`, `radius_px(kind, w, h, s)`, `elevation(kind)`, `set_legacy(on)` | the look: stroke plate + fill plate inset 1 px with radius r-1 (no dark fringe); `paint_window` for top-level popup windows whose corners the window server cuts. Registry = `kind_radius` / `kind_elevation` tables; a new kind = one entry |
| `uikit/uisurface.fi` (roles) | `paint(kind, x, y, w, h)` on the current fUi canvas, `paint_on(z, kind, ...)` for scene draw callbacks, `paint_window(kind, ...)`, `fill(kind)`, `stroke(kind)` | colours from `wlibc.theme` roles (card `T_PANEL`, dialog `T_DLG`, chip `T_BTN`, others `T_MENU`; stroke `T_LINE`); `wlibc.aa_old()` selects the legacy look (counter-proof) |
| `uikit/uiflyout.fi` (pure placement) | `place(ax, ay, aw, ah, w, h, screen_w, screen_h, s)` then `x()`, `y()`, `side()` (`SIDE_ABOVE` / `SIDE_BELOW`) | centred on the anchor, above it (taskbar) if it fits else below, `SP_2` gap and screen margin |

Usage in a canvas callback: `uisurface.paint_window(uisurface.K_TIP, x, y, w, h)` replaces a hand-made plate.
A scene that fills a whole frameless window (control panel, own-window menu) builds into `fuiscene.window_plate(root)`,
never a full-size `fuiscene.card` / `fuiapp.panel`: those use the scaled panel radius inside the server's `win_round` cut
and draw a second corner arc with a colour seam (gate `tools/aacorner`, mutant red).
Gate: `bash tools/uicheck/run.sh` (seconds, no QEMU).

Layers: tokens (`lib/fui/tokens.fi`) -> roles (`uitheme.theme`, `fuiscene.R_*`) -> primitives
(`fuiscene.cv_*`, `painter.*`, `uidraw.rect`) -> **components (`kernel/user/uikit/*`, `fuiscene`)** -> apps.
Apps call components only. Primitives outside component files are counted by `tools/uicheck`.

## 2b. Layers (r1304, measured 08.12.2026 on main d6a02ef00)

The audit's "three UI layers" are **one stack**, not three parallel toolkits. Each layer may import only the layers
below it; `tools/layers` (gate `layers`) enforces it with the layer names in `tools/layers/layers.tsv`.

| layer (`layers.tsv`) | what | who uses it (direct importers, ring 3) |
|---|---|---|
| `framework` = `lib/fui` | Firn library: scene tree, widgets, viewport, painter, tokens, `comp` (integer blend / region, usable in both rings), `rowscroll` | everybody below; ring 0 only the integer core (`kernel/ui/wm*` imports 9 `fui.*` modules) |
| `uihost` = `fuiapp.fi` + `fuiapp/` (window, events, canvas host, immediate-mode widgets in `host/h*.fi`), `fuib`, `uitheme/`, `fuied/` (text editor), `uikit/` (components: plate, surface, flyout, glyph, icon, draw), `fuiglyph`, `symvar`, `lineout` | window + pixels + events of one program; the shared components | 97 programs import `fuiapp` directly, 81 use `uikit` |
| `uiscene` = `fuiscene.fi` + `fuiscene/` | retained scene API (`fuiscene.button/table/pane/dialog`, layout, focus, a11y nodes, pixel scroll) on top of the host and `fui.scene` | 132 programs (settings 36, taskmgr 8, explorer 6, ...); 60 of them also use `fuiapp` |
| `app` = everything else in `kernel/user/` | programs | - |

Counts of programs that use neither are mostly services. Only 3 programs import `fui.painter` / `paint.canvas` raw
(terminal x2, one top-level file); the raw-primitive ratchet is `tools/uicheck`.

**Rules (checked by `tools/layers`, counter-proofs in `tools/layers/run.sh` section 1b):**

1. Upward imports are red: `uikit` / the host must not import `fuiscene`; `lib/fui` must not import any `kernel/user/*` UI. No file exceptions.
2. `forbid kernel uihost` / `forbid kernel uiscene`: ring-0 code (`kernel/ui/**`, the kernel window server) must not import
   ring-3 UI modules. It may use `lib/fui` integer core (`core`, `comp`, `region`, `navnum`).
3. New programs: **fuiscene for retained UIs** (settings-like windows, lists, dialogs) plus `uikit` components; **fuiapp
   directly only for canvas programs** (lock screen, login, compositor client) that own every pixel. Never raw `fui.painter`.
4. One implementation per concern; if two exist, the lower layer wins and the upper one calls through.

**Duplicates found (concern -> files), and what was done:**

| concern | duplicates | state |
|---|---|---|
| alpha blend of one channel / colour | `uikit/uidraw.blend,mix8` = `lib/fui/comp.blend,mix8` (same formula) | **merged**: `uidraw` copies deleted, 8 call sites use `comp.blend` (gates `paint`, `themestore` list updated) |
| colour mix of two theme colours | `uitheme/thcolor.mix` (truncating, /100), `lib/fui/tokens.mix` (rounded, /100), `fuied/fewidget.mixc` + `fuied/fecore.ta_misch` (truncating, eighths; the former host copy in `hdraw` is gone) | **merged** (r1325): all call `lib/fui/comp.mix(a, b, num, den)` (per channel round half up); former truncating callers move by at most +1 per channel |
| multi-line text area | `fuied/` (retained scene editor) | **merged** (r1326): the immediate host (`fuiapp/host/hdraw.fi`) had its own copy of the text area (34 `ta_*` functions, `hbase.TS_*`), but no host constructor ever created a `K_TEXTAREA` widget, so the copy was unreachable and is deleted together with its event branches; `hdraw.fi` is now ~400 lines. The shared helpers `cp_len`, `printable`, `is_word_char`, `cell_width`, `decimal_text` stay in `fuiapp/hosttext.fi` |
| viewport / scroll | `fuiscene/fsctpix` + `fsedpix` (pixel scroll per table / editor slot) over `fui/rowscroll`; the host path scrolls by rows | slot accessors `vp()` look equal but own different backing arrays: no merge. Host-path pixel scroll: roadmap |
| password eye | `glogin.eye_paint` = `lock.eye_paint` (one-line wrappers over `fuiapp.eye_in`) | harmless wrappers, left |
| sign-in helper wrappers | `glogin` / `lock`: `p_caps`, `p_status`, `sy` | left (one-liners over `signin` / `capshint`) |

## 2c. Compositor paths (r1304)

| path | what | state |
|---|---|---|
| **kernel window server** `kernel/ui/wm.fi` (1 351 lines) + `kernel/ui/wm/` (56 files, 19 290 lines with `wm.fi`), `profile kernel` | owns the window table, z-order, input routing, damage, blend / blur / shadow, scan-out, trusted dialog, lock seal | **default**: it composes and presents every frame unless `wmd present` is attached |
| **ring-3 compositor** `kernel/user/wmd.fi` (entry) + `wmd/*.fi` (~2 200 lines) + `wmdgpu.fi`, started with the boot word `wigapp=/bin/wmd,...` | S3 shared buffers + table page, S4 shadow observer that judges the kernel picture pixel for pixel (`tools/comp/shadow.sh`), S5 `present` (takes scan-out, kernel watchdog falls back), S6a/b shadow + chrome composed in ring 3 | **opt-in**, not started by default (`docs/COMPOSITOR.md` stages S0..S7; S7 "delete the kernel painters" not started) |
| task bar | ring-3 program `/bin/taskbar` (started by `kernel/ui/kgui/kgsvc.fi`), window 0 of the scene host since r381; its rectangles are scene nodes but 13 of its 23 files import `fuiapp` and 2 import `fuiscene`; the painters draw with `uidraw` / `fui.painter` | the kernel wm does **not** paint the bar; the audit remark "bar bypasses fUi" means these raw painters |

### 2c.1 Task bar on scene nodes (r1328 plan)

State today (counted in `kernel/user/taskbar/`, 21 files + `taskbar.fi`, ~10 000 lines):
- `tbpaint.bar_build` already creates scene nodes, but only **ghost** nodes (`fuiscene.ghost_button` / `ghost_space`, `fsimage.fi`) from the item table `tbbase.bi_{x,y,w,h,k,l}`. They carry focus and accessibility actions, no pixels.
- Pixels come from `tbpaint.paint_band` (lines 287-864, one function of ~580 lines): it paints the whole band into a private buffer with `uiicon.icon_*`, `uidraw.clip_set/disc16`, `comp.mix/blend`, then `bar_push` copies the band into the scene canvas.
- Hover / press / motion (`tbhover` 1019, `tbmotion*`, `tbstatus` 1253 lines) keep their own per-item state outside the scene.

Plan (each step lands alone, pixel-identical, gates below must not get worse):
1. **Item kind** `bar_item` in the fuiscene kind registry: a real node per bar item (start, pins, tray fields, clock) with the item rectangle; its painter calls the existing per-item paint code. `paint_band` is split into one function per item kind first (pure move, no pixel change); the band buffer stays as the node target.
2. **Node state**: hover / pressed / focus / running-indicator move into node state; `tbhover` writes node state instead of repainting by hand.
3. **Damage per node**: a changed node marks only its rectangle; `bar_push` copies the damaged rectangles, not the band (idle cost goes down; check `idlebudget`, `tools/stationaer.sh`).
4. **Drop direct primitives**: `uidraw.clip_set` and friends are only reachable from the kind painter files; `tbpaint` no longer imports `uikit.uidraw`.
Not in scope: `kernel/user/fuiapp/host/*` (split in progress by another worker), kernel wm.
Gates per step: win11bar, barscene, barpop, barctx, taskpreview, launchfocus, menualive, menuflick, alttab, svgicons, design, look, `desktop --level quick`, a11y; baseline on main: barscene 21/8, win11bar 39/5, design 9/1, look 38/3, desktop 110/8 (target: equal or fewer FAIL lines per gate).
Status (9.12.): the per-item split that step 1 needs has landed. `tbpaint.paint_band` is the band frame plus one call per item kind into `kernel/user/taskbar/paint/` (README there): `tbpstart` (start + its trace line), `tbpnav` (task view, chevron), `tbppins` (`paint_pin(i)`), `tbprun` (`paint_app(i)`), `tbpfield` (tray group, `paint_field(f)`), `tbpglyph` (status glyphs), `tbpplug`, `tbphint`, `tbptrace`. Pure move: the bar band of the win11bar screendumps (desktop, badge, task view, tray) is pixel-identical to main outside the clock digits; FAIL lists of win11bar 39/5, barscene 21/8, barpop 9/1, launchfocus, menualive, design 9/1 equal main.
Status (9.12., r1335): files under 400 lines now: `tbhover` -> `tbh{paint,step,tip}`, `tbstatus` -> `tbs{conf,diag,battery,plug,field,base}`, `tbpaint` -> `tbbandpaint` + `tbbar{node,click,pump,base}`; `uidraw` is only imported by painter files (`paint/tbpframe`, `paint/tbphint`, `paint/tbpnet`); pure moves, `fnproof` items identical.
Status (9.12., r1335 step 2): the bar is painted BY its scene nodes. `taskbar/tbbarnode.bar_build` creates the root as frame node (`fuiscene.bar_frame`), one `bar_item` node per item (`fuiscene.bar_item`, `ud` = `K_START/K_TV/K_CHEV/K_PIN+i/K_TASK+i/K_FIELD+f/K_PLUG+q`, rectangle from `bi_*`) and, after the items, the overlay nodes `KEY_GHOSTS` (motion ghosts) and `KEY_HINT` (hover plate) (`fsbarnode.fi`, one registered hook `tbbarpass.draw_node`). `tbbandpaint.paint` only calls `tbbarpass.request` + `refresh`; the next scene paint runs the pass: the frame node borrows `bar_r` as painter target (`hosthead.surf_borrow`), each node paints its item, `bar_overlay` ends the pass (`tbbarpass.settle`) and copies `bar_r` over the canvas. The band loop and `bar_push` are gone (painters write straight into `bar_r`). Group dashes stay inside the pin / app painters: they read the pill geometry of the item that was just painted. The tray group capsule is painted with the frame, before the items.
Status (9.12., r1335 step 3): hover / pressed come from the scene node state. The hook gets `(key, plate_state)`, `tbbarstate` hands it to the painters (`hot` / `down`) and remembers what each node was painted with; `tbbarstate.poll` (main loop, only when the pointer moved or an item still shows a state) compares live node states with it and asks for a scene paint. Damage per node: a state change marks that key; the next pass is PARTIAL: frame, group capsule, every item touching the span (item rectangle +- dash reach, group capsule for grouped tray fields) and the overlays are painted inside a clip of that span (`tbpframe.span_set/band_clip`); `requests` (about 25 callers) stay full passes. Self-test `tools/bardamage/run.sh`: with `damage_check=1` each partial pass is compared pixel by pixel with a full pass into a reference buffer (`tbbarcheck`); `damage_check=2` skips the overlays (counter-proof, must differ). Tooltip text plate (`hover_step`) is still polled from the mouse. Step 4 (drop direct primitives) is open.

Floating bar (r2179): the bar window is a transparent band (dock gap + island + head room). `taskbar/tbisland` publishes the app island and the status island as window panes (`kernel/ui/wm/wmpanes.fi`); the window server paints the glass of each pane and lets clicks between them fall through. Sizes come from the theme tokens `M_DOCK_RADIUS`, `M_DOCK_GAP`, `M_DOCK_PAD`.

Docked under a maximised window the islands melt into one strip. Every button is then a cell over the whole thickness, flush with the ends of the edge (the screen corner hits start or the clock); start and app symbols share one size, 32 pt in a 48 pt bar (`taskbar/tbcell`).

Target architecture: `wmd` (ring 3, fUi scene for chrome and effects) is the compositor; the kernel keeps framebuffer / flip,
input capture, the window policy table, lock seal and trusted dialog; `wm.fi` shrinks to the policy table plus fallback.
Order of work: see the numbered roadmap items "UI layers" (r1304 follow-ups).

## 3. Rules for every UI change

1. Search first (`search`, `grep -r kernel/user/uikit kernel/user/fuiscene lib/fui`). If a component exists, use it.
2. No colour literals (palette ratchet `tools/palette/ratchet.py`), no raw primitives outside component
   files (`tools/uicheck/ratchet.py`): both counters only shrink.
3. New variant = new entry in the component's kind registry, not a copy.
4. Gate per component: pixel equality of the same component in two contexts + a mutant (old look) that
   must go red (`tools/uicheck/run.sh`).
5. Before landing: rebase origin/main, respect the owners above, run the ratchets.
6. fUi is the only drawing way: programs import `lib/fui` / fuiscene / fuiapp directly (no wrapper-library
   duty); status symbols come from `fui.ds_symbol`. `tools/check-ui.sh` (recursive over `kernel/user`) is red
   on raw control drawing and on new importers of the legacy `uikit.uidraw`; `tools/symbols/` on new symbol paths.
