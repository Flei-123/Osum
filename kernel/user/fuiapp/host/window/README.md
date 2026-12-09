# host/window

Widget table and canvas state split from the former hwindow.fi: hwcore (accessors), hwcanvas (event ring, dirty rects), hwimage (image/graph/control metrics), hwtext (text + say_*).
Shared state and constants stay in the small `*base` module and the parent `h*.fi`. See `../README.md` for callers and gates.
