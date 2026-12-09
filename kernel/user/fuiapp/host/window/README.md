# host/window

Widget table and canvas state split from the former hwindow.fi: hwcore (accessors), hwdirty (dirty rects, blink), hwring (event ring, graph), hwmetric (control and image metrics), hwpaint (window begin, background), hwtext (text, say_*).
Shared state stays in `hwindow.fi` and `hwbase`. See `../README.md` for callers and gates.
