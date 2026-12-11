# kernel/user/terminal

Ring 3 terminal window (`kernel/user/term.fi` is the program, `session.fi` its main loop).

- `session.fi` window, event loop, painting order (strip, text area, zoom overlay), title-bar strip set-up and drag range.
- `tabs.fi` tab list, layout of the text area below the strip, zoom applied to every tab (`apply_zoom`).
- `tabstrip.fi` the tabs in the title bar (server `win_cap_strip`): sizes in base pixels times the interface scale, hit test, paint.
- `zoom.fi` font size steps (8..36 px, 14 = 100 %), `zoomhud.fi` the "120 %" overlay, `zoomstore.fi` saves the last size as the
  setting `terminal.font.size` (new windows start with it; Ctrl+0 returns to the shipped 14 px).
- `hotkeys.fi` tab and zoom keys (`KEY_ZOOM_*`; Ctrl+Plus/Minus/0 come from `drv/hid/kbd.fi`, Ctrl+wheel from `ui/wm/wmzoom.fi`).
- `viewstate.fi`, `cellpaint.fi`, `interact.fi`, `ptyback.fi`, `keymap.fi`, `dump.fi`, `launch.fi`, `tint.fi` grid widget, painting,
  mouse/clipboard, pty backend (size changes reach the shell as TIOCSWINSZ), key encoding, serial dump for gates, shell start, colours.

Gates: `tools/termr3` (`termr3`, `termr3-features`, `termr3-keys`, `termr3-zoom`).
