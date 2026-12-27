# kernel/user/settings

Pages and layout of the Settings app (`/bin/settings`, entry point `kernel/user/settings.fi`).

- `setbuild.fi` builds the scene: glass header, side navigation (account, search), one column of plates, scrolling pane.
- `page/` is the glass page (header, account, search) and its style sheet; see `page/README.md`. Gate: `tools/settingsglass`.
- `settok.fi` is the bridge to the Firn fUi design system: spacing, radius and type tokens come from
  `fui.ds_tokens_prim` / `fui.ds_tokens_type` of the pinned Firn toolchain (`firn.toolchain`), nothing is copied.
  Layout code asks for a token (`settok.space(SP_L)`), never for a literal pixel count.
  `base_*` return unscaled pixels for scene nodes, the other accessors apply the window scale for canvas drawing.
- `setbtlist.fi`: device rows of the Bluetooth page ("My devices" above the named scan results, type icon, state line, actions per row); `kernel/user/setbt.fi` keeps the page controls and the `/dev/btctl` calls. Gate: `tools/bt/settings.sh`, pure model in `lib/bt/uistate.fi`.
- `ui/` holds the generic Windows-11 components (expander card, related-settings cards, support section, illustration slot, plain rows); see `ui/README.md`. `setpadpage.fi` is the Touchpad page built from them (+ the Advanced gestures sub-page, page 25), `setrectstp.fi` its rect reports for `tools/settingstp`.
- `setids.fi` holds the widget ids (gate `tools/setids`), `setpages.fi` and `set*.fi` the page contents.
- `setpages.fi` keeps the shared page builders; page state and handlers live in per-topic modules:
  `setnavpage` (page lookup, group rows, nav list) and `setnavhit` (side heads, search results, tile callbacks), `setrects` (hit rectangles), `setbus` (action-bus reports and setters),
  `setmouse` / `settp` (pointer and touchpad), `setpower` (power profiles), `setupd` / `setsysupd` (update channel and system update).
- `setcaps.fi` is the capability gate (`docs/SETTINGS-CAPS.md`): controls the device cannot operate are greyed with a reason; `setcapmap.fi` (+ `setcapin/net/sys.fi`) maps widget ids to `hwcaps.CAP_*`, manifest fields use `needs` lines. Gate: `tools/settingscaps`.
- `settok.gutter()` / `edge_inset()` / `HEADER_H` / `SEARCH_H` / `CONTROL_H` replace the old literal 8/16/28/30/52 px. Cards use SP_L padding;
  fixed-width controls are clamped to the card's inner width (`setdevice.fitw/fitn/first_of` via `setbase.card_room`).
- Wi-Fi page (`setnetsub.page_wifi`): `setwifibar` (status line / InfoBar, kind from `setwifi.status_severity`), `setwifilist` (one free-standing card per network:
  signal icon, name, status subtitle; never raw dBm), then the password card and the button row. No box around the list or the buttons.
- `setsidefit.fi` owns the side-navigation row heights (window-height dependent) and the shrink-to-fit rule.
- Panes (`fuiscene.pane_open`) always fill the space the parent leaves over; do not compute heights by hand.

Gates: `tools/settingsman`, `tools/settingsfit`, `tools/settingstp`, `tools/setids`, `tools/bt/settings.sh`,
`tools/look`, `tools/design`, `tools/midline`, `tools/settingspreview` (host pictures of the pages, no QEMU).

## Storing

Files that `settingsd` owns (`theme.conf`, `mouse.conf`, `fonts.conf`, ...) are never written here. There are two calls,
both ending in `kernel/user/confstore.fi`:

- whole page: build the key=value text, `setcore.stored_save` sends one `settings.set` per changed field;
- one value: `confstore.set_key`, then `setcore.stored_ok` (writes the file itself only on an image without a broker).

Every account can change them that way; a field without a schema key is a failure, never dropped silently. A new
control needs a row in `tools/settingslive/controls.tbl` (store path + consumer), a new `etc/settings.schema` key reaches
installed devices through `tools/ota/overlay-assets.txt`. Gate: `tools/settingslive`.

## Entry program split (`kernel/user/settings.fi`)

`settings.fi` only holds `u_start` (scene start-up) and the main loop. The rest moved here (the button chain became one `on_<id>` function per button), so each module stays under ~300 lines:

- `setconst` / `setkeys` / `setstate`: former file-level consts, message-key strings and state statics. Loop-local state that handlers share
  (`arr_*`, `net_ahead`, `ping_vor`, `deadline_ahead`) is a static in `setstate` now.
- `setpoll`: per-iteration housekeeping (arrangement hot-plug, network refresh, per-tab polls, theme/resize/pane reports).
- `setkbd`: search-entry sync, keyboard shortcuts, `translate` (shortcut key -> 0 when consumed).
- `setclick`: click classification (tab/package/choice/menubar/slider) and the slider branches; button clicks go to `setbtn.dispatch`.
- `setbtn`: the button id chain (first match wins, order = original order); handlers live in `setbtnscheme`, `setbtndisplay`,
  `setbtnclock`, `setbtnsystem`, `setbtnacct`, `setbtnbook` (`on_<id>` per button).

## System page split

The former `setsystem.fi` lives in `setsysbase` (state buffers), `setsysnet` (state/heads read, live net rows) and `setsysask` (system area, load/answer/set), `setsysmanid` and `setsysmanbind` (manifest binding: id/buf/bk/wd lookups), `setsyspkg` (package pages, manifest fields, `pkg_*`) and `setsyscat` (categories, tab names, accent sliders, page fill). Callers import the module they need.

## Sidebar groups and page numbers

The sidebar, breadcrumbs and search come from `../settings.d/settings.routes`; `settings.pagemap` maps a page number to its route. Groups: System (24 start page, Display 1, Monitors 32, Advanced display 19, Sound 29, Power 16, About 17, Recovery 37, Developer 34, Advanced system 11), Bluetooth & devices (23, Bluetooth 31, Mouse 15, Touchpad 30), Network & internet (3, Wi-Fi 22, Connections 5, Details 33; the USB tethering row appears on page 3 while `/proc/usbnet` reports an adapter), Personalization (0 = colours: mode, accent, scheme; Background 38, Taskbar 20, Effects & font 21, Themes 7 incl. export/import), Apps (18, Autostart 36), Accounts (4, Sign-in 26 = password + PIN, Cloud 8, Sync 9), Time & language, Privacy & security, Updates. Numbers 25, 27 and 28 are free (`settings.fi` falls back to page 0 for a remembered page without a route). Old deep links (`settings://display`, `settings://network/bluetooth`, ...) are `alias` lines at the end of the route table.
