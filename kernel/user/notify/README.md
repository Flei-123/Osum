# notify

Notification cards and the notification list of the clock flyout.

- `notecard.fi` -- card model and drawing (18 slots: toast slot 0, 16 list cards, 1 spare).
- `notifc.fi` -- turns the bus ring (16 entries) into merged rows, handles card clicks. All rows are kept; the
  flyout (`calpop.fi`) shows them in a `fuiscene` pane (slot 1) that scrolls by pixels on `fui.viewport`.
- `notetext.fi` -- humanized notification text.

Callers: `kernel/user/calpop.fi`, `kernel/user/barpop.fi` (toast), `kernel/user/taskbar/*`.
Gates: `calpop` (scroll: `tools/calpop/scrollcheck.py`), `notecard`, `hotnote`, `popesc`, `startcrash`.
