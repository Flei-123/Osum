# lib/dbus

D-Bus **client** side only; the bus itself is the reference `dbus-daemon` from the shared glibc runtime.

- `wire.fi`: marshalling and bounds-checked reading; `message.fi`: header; `conn.fi`: socket, SASL EXTERNAL, calls,
  replies, signals, match rules.
- Callers: `kernel/user/portald.fi`, `kernel/user/secretd.fi`. Gates: `tools/xdgportal/run.sh`, `tools/secretservice/qemu.sh`.
