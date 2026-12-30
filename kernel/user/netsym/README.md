# kernel/user/netsym

Network status symbols (and the fUi status-symbol entry) shared by the tray, the lock screen, the Wi-Fi settings page and the tray popup.

- `symbols.fi` -- network state + kind -> symbol class (LAN, blocked, offline, Wi-Fi); the drawing is `lansym` / `wifisym`.
- `level.fi` -- cached Wi-Fi signal level (0..4).
- `statussym.fi` -- osum's entry to fUi's status symbols (`fui.ds_symbol`: Wi-Fi, cable, battery, speaker, mic, Bluetooth, device types); plus plain `fui.ds_icons` glyphs by id (`draw_icon`) and the battery marks (`battery_flags`); installs the full icon set, adapts osum colour words.
- `wifisym.fi` -- the Wi-Fi fan through `statussym`.
- `lansym.fi` -- the wired states (online plain; no internet and blocked with the amber mark; offline struck through) through `statussym`.

Callers: `qsnet/`, `qsnetdraw.fi`, `settings/setbtlist.fi`, `taskbar/paint/tbpnet.fi`, `taskbar/paint/tbpglyph.fi`, `lockstatus.fi` (the network tile of `lock.fi` and `glogin.fi`), `settings/setwifilist.fi`, `traypop.fi`, `signin.fi`.
Gates: `statussym` (lint against old paths), `netsym` (tools/netsym), `symbols` (tools/symbols).
