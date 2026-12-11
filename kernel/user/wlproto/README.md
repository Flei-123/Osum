# kernel/user/wlproto

Generated Wayland interface-name tables. `wlproto.fi` (parent folder) holds the interface numbers, request/event opcodes and error codes; this folder holds the name strings.

- `wlprotoname.fi`: `name_len`, and `name_at` which dispatches to the two halves.
- `wlprotonamea.fi`, `wlprotonameb.fi`: `name_at` for the first/second half of the interfaces. Split only to keep each generated file under the 2000-line giant limit of the `layers` gate.
- All files come from `tools/wayland/gen.py` (`gen.py name|namea|nameb`); do not edit by hand.
- Callers: `kernel/user/wayd/wd_wire.fi`, `wd_errors.fi`. Gate: `tools/wayland/run.sh` compares the generated output with these files.
