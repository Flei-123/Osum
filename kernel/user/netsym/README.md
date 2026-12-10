# kernel/user/netsym

Network status symbols shared by the tray, the lock screen, the Wi-Fi settings page and the tray popup.

- `symbols.fi` -- network state + kind -> symbol class and icon-font glyph (LAN, blocked, offline, Wi-Fi).
- `level.fi` -- cached Wi-Fi signal level (0..4).
- `wifisym.fi` -- the Wi-Fi fan, drawn by fUi's one symbol system (`fui.ds_symbol`); callers pass osum colour words.

Callers: `taskbar/paint/tbpnet.fi`, `taskbar/paint/tbpglyph.fi`, `lockstatus.fi`, `settings/setwifilist.fi`, `traypop.fi`, `signin.fi`.
Gates: `netsym` (tools/netsym), `symbols` (tools/symbols).
