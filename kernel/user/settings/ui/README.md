# kernel/user/settings/ui

Building blocks of single Settings pages. A page asks for a component; none of them knows a specific page or setting.
The rows themselves are `../setrow.fi`.

- `expander.fi` - a row that unfolds the rows after it.
- `related.fi` - rows that open another route (URI).
- `illust.fi` - illustration slot: finger-dot picture plus arrow/action rows.
- `lines.fi` - picks one entry out of a "\n"-joined menu message.

Callers: `setpadpage.fi` (Touchpad page). Click routing: `setclick.fi` (`expander.owns`, `related.owns`). Gates: `tools/settingstp`, `tools/setids`.
