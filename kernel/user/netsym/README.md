# kernel/user/netsym

Network status symbols (and the fUi status-symbol entry) shared by the tray, the lock screen, the Wi-Fi settings page and the tray popup.

- `symbols.fi` -- network state + kind -> symbol class and icon-font glyph (LAN, blocked, offline, Wi-Fi).
- `level.fi` -- cached Wi-Fi signal level (0..4).
- `statussym.fi` -- osum's entry to fUi's status symbols (`fui.ds_symbol`: Wi-Fi, battery, speaker, mic, LAN) and plain fUi icons (`draw_icon`); installs the full icon set, adapts osum colour words.
- `wifisym.fi` -- the Wi-Fi fan through `statussym`.

Callers: `taskbar/paint/tbpnet.fi`, `taskbar/paint/tbpglyph.fi`, `lockstatus.fi`, `settings/setwifilist.fi`, `traypop.fi`, `signin.fi`.
Gates: `netsym` (tools/netsym), `symbols` (tools/symbols).
