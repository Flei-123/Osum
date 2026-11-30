# Editions

An edition is a runtime profile: product name, design (theme preset, wallpaper) and, later, preinstalled apps and defaults. No brand name lives in a path, identifier or key.

## Files
- Repo: `editions/<id>.conf`. `standard.conf` is the build default and the source of the brand fields (`product`, `kernel`, `vendor`, `slug`, `web`, `feed`; env `OSUM_BRAND_<FIELD>` overrides). Other editions inherit missing identity fields from it; `{{PRODUCT}} {{KERNEL}} {{VENDOR}} {{SLUG}} {{WEB}} {{FEED}}` are replaced at build time.
- Design keys: `theme` (preset in `assets/themes`), `wallpaper` (file in `/etc/wallpapers`).
- Image: `tools/brand/editionprofile.py` writes `/etc/editions/<id>/edition.conf` (plain `key=value`, theme axes resolved) and `/etc/editions/index`. The active id is `/etc/edition` (missing = `standard`).

## Runtime
- `kernel/user/editionio.fi`: `active()`, `load(id)`, `value(key)`, `activate(id)` (writes `/etc/theme.conf`, `/etc/wallpaper`, `/etc/edition`).
- `kernel/user/product.fi` overlays the active profile on `/proc/brand`; `slug` stays the build slug so ESP paths and protocols do not change.
- CLI: `edition` (active id), `edition list`, `edition show <id>`, `edition set <id>`.
- Settings > Info: field Edition + button Apply edition. Installer: field Edition (arg `edition=<id>`), written on the target next to the device name.
- A running session keeps its colours until the next sign-in.

## Kept on purpose
Kernel name `Osum`, protocol banners, crypto labels, OIDC/schema ids, legacy ESP slugs (`kernel/user/ota/otaloader.fi` D_LEGACY), provider module `kernel/app/prov_xoffi.fi`.

## Gates
`tools/edition/run.sh` (profiles, guest switch standard/gaming incl. theme and wallpaper, counter-checks), `tools/brandcheck/run.sh` (names in content AND paths, counter-proofs, build with a test brand).
