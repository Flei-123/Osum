# lib/bootanim

Boot animations shared by the loader and the kernel.

- `spinner.fi`: the eight-dot spinner (geometry, fade, anti-aliasing). Single source for the loader
  (`boot/common/splash.fi`) and the kernel (`kernel/gfx/bootsplash.fi`), which continues it pixel for pixel.
- `styles.fi` + `canvas/fx/glow/rings/...`: opt-in loader scenes (`bootanim mix|ignite|sunrise|particle|reactor`),
  rendered by `boot/uefi/scene.fi`; they freeze at ExitBootServices (the kernel only keeps their picture until the desktop).

Tests: `tools/bootanim/run.sh` (scenes, host), `tools/ksplash/run.sh` (loader -> kernel handoff, QEMU).
