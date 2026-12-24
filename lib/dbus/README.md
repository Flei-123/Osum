# lib/dbus

D-Bus **client** side only; the bus itself is the reference `dbus-daemon` from the shared glibc runtime.

- `wire.fi`: marshalling and bounds-checked reading; `message.fi`: header; `conn.fi`: socket, SASL EXTERNAL, calls,
  replies, signals, match rules.
- Caller: `kernel/user/portald.fi`. Gate: `tools/xdgportal/run.sh`.
