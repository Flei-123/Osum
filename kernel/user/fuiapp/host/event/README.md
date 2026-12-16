# host/event

Event handling split from the former hevent.fi: hevdown (mouse down), hevkey (keys, menus), hevwin (windows, frame paint).
Shared state and constants stay in the small `*base` module and the parent `h*.fi`. See `../README.md` for callers and gates.
