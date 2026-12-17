# kernel/user/settings/ui

Generic building blocks of the Settings pages (Windows-11 look). A page asks for a component; none of them knows a
specific page or setting.

- `expander.fi` - expander card: header row (icon, title, subtitle, trailing controls, chevron) + body built only while open.
- `related.fi` - "Related settings" section: chevron cards that open another route (URI).
- `support.fi` - "Related support" section: an expander with help lines.
- `illust.fi` - illustration slot: finger-dot picture plus arrow/action rows.
- `rows.fi` - plain rows for expander bodies: dropdown, checkbox, slider (capability gate included).
- `navrow.fi` - row table that lets `expander` / `related` tiles repaint from a slot number.
- `lines.fi` - picks one entry out of a "\n"-joined menu message.

Breadcrumb header: `kernel/user/navview.fi` (`crumbs_row`, used by `setnavhit.nav_header`), parents are links, the current page is bold.

Callers: `setinput.fi` (Touchpad page). Click routing: `setclick.fi` (`expander.owns`, `related.owns`). Gates: `tools/settingswin11`, `tools/settingstp`, `tools/setids`.
