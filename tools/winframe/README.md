# tools/winframe

Gate `winframe`: every window has exactly one title bar, and who draws it follows from the Wayland protocol
(`kernel/user/wayd/wd_deco.fi`), never from the application.

- `run.sh` boots the window server with wayd and one client per negotiation case; counter-proof: a mutant wayd
  that ignores `set_mode` must show two bars.
- `wldeco.c` the client, `barcount.py` counts the bars on the screenshot.

Move, resize, maximize, minimize and close of a client-side window are covered by stage F9 of
`tools/linuxapps/gate.sh` (Firefox).
