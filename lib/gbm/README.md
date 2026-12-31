# lib/gbm

`libgbm.so.1`: buffers for pixels that programs hand from one to the next, with the calls of Mesa's `gbm.h`.

    firnc --shared --opt-level=release-fast lib/gbm/libgbm.fi -o libgbm.so.1

| file | job |
|---|---|
| `libgbm.fi` | the library |
| `device.fi` | the card and what it can do |
| `bo.fi` `map.fi` | buffers; their pixels for the CPU |
| `buffer.fi` | handles of the kernel, counted per device |
| `object.fi` | what the pointers stand for |
| `surface.fi` | windows without a desktop: always refused, on OrientOS only the desktop drives the display |

Rules:
- `lib/egl` reads the structs of `object.fi` too, so `libEGL.so.1` and `libgbm.so.1` have to be built from the same source.
- Whoever names no order of the pixels gets rows (`wsi/modifier.fi`).

Test: `tools/gles/tests/gbm.c`, run by `tools/gles/hwtests.sh DEVICE`.
