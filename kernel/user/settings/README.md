# kernel/user/settings

Settings application pages, state, and widget ID registry.

- Entry point: `kernel/user/settings.fi` (dispatches events and mounts pages).
- Widget ID registry: `kernel/user/settings/setids.fi` (single source of truth for all `K_*` widget IDs and `*_SPAN` ranges; verified by `bash tools/setids/run.sh`).
- Shared state: `kernel/user/settings/setbase.fi` (`kval[]` indexed by core keys `< setids.K_COUNT`).
- Page builders: `setpages.fi`, `setbuild.fi`, `setdevice.fi`, `setsystem.fi`, `setdisplay.fi`, `setwifi.fi`, `setfont.fi`, `setinput.fi`, `setreset.fi`, `setupdate.fi`, `setwallpaper.fi`, `setautostart.fi`, `setsearch.fi`, plus `kernel/user/setbt.fi` and `kernel/user/setmixer.fi`.
- Gates: `tools/setids/run.sh`, `tools/bt/settings.sh`, `tools/settingsfit/run.sh`, `tools/uiaudit/run.sh`, `tools/noopaudit/run.sh`, `tools/settingstp/run.sh`, `tools/settingswifi/run.sh`.
