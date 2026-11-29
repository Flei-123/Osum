# Procedural wallpapers (lib/wallgen)

A wallpaper does not have to be a picture. `/etc/wallpaper` may hold a
**recipe** of 12 bytes instead of a 518 KB OSYM image; the desktop, the lock
screen and the sign-in screen render it into the same 480 x 270 B G R A
buffer they would have read the picture into, then scale it as before.

## Recipe format

| offset | size | meaning |
|---|---|---|
| 0 | 4 | magic `OSWG` |
| 4 | 4 | style id, little endian (1..8) |
| 8 | 4 | seed, little endian (moves stars, curves, hills) |

An unknown style id makes the file "not a wallpaper": the loaders fall back
to the gradient of the scheme, exactly like a broken OSYM file.

## Styles

| id | style | shipped as |
|---|---|---|
| 1 | aurora: night sky, stars, two aurora curtains, hills | `aurora.wall` |
| 2 | nebula: domain-warped gas clouds and stars | `nebula.wall` |
| 3 | dunes: sunset, sun glow, four shaded dune layers | `dunes.wall` |
| 4 | ridges: moonlit blue hour, six misty mountain ridges | `ridges.wall` |
| 5 | silk: glowing ribbons on dark blue | `silk.wall` |
| 6 | synth: synthwave sun, mountains and neon grid | `synthwave.wall` |
| 7 | mesh: soft pastel mesh gradient (a light wallpaper) | `pastel.wall` |
| 8 | planet: ringed planet in space | `saturn.wall` |

The image puts every recipe under `/etc/wallpapers/`. Settings > wallpaper
path `/etc/wallpapers/aurora.wall` copies it to `/etc/wallpaper`.

## Code

- `lib/wallgen/wallgen.fi`: recipe check and the render loop (column by
  column, dithered to 8 bits).
- `lib/wallgen/registry.fi`: style id -> style function.
- `lib/wallgen/styles/*.fi`: one file per style, `fn <style>(Ctx) -> Rgb`.
  Values that only depend on the column are cached per column.
- `lib/wallgen/noise.fi`, `stars.fi`, `shade.fi`: value noise / fbm, soft
  stars, colour helpers and gradients.

A new style = a new file in `styles/`, one line in `registry.fi`, one
recipe in `assets/wallpapers/`.

## Checks

- `bash tools/wallgen/run.sh`: every style renders, is opaque and not flat;
  bad recipes are refused; every shipped recipe is accepted (host only).
- `bash tools/wallgen/run.sh preview out.png`: contact sheet of all
  shipped recipes.
