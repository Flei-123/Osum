# lib/wsi

What pixels need on their way to a desktop. Used by `lib/egl`, `lib/gles`, `lib/gbm` and `lib/vulkan`.

| file | job |
|---|---|
| `fourcc.fi` | names of Linux for kinds of pixels |
| `modifier.fi` | numbers of Linux for the order of pixels; a chip with other tiles gets a line there |
| `wayland/client.fi` `wayland/protocol.fi` | libwayland-client of the application, requests |
| `wayland/link.fi` `wayland/memory.fi` | a connection, buffers the desktop can read |
| `wayland/window.fi` | pictures of one window: sent, given back, paced by the desktop |

Tests: `tools/gles/windows.sh`, `tools/gles/hwtests.sh DEVICE`.
