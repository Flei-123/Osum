# bridgegui

Ring-3 fUi window "JARVIS" for the bridge helper (jarvisd), shipped in the jarvisd store package.

- `bgmodel.fi` reads the bridge files (`/var/jarvis/link`, `/var/jarvis/state`, `/etc/jarvis/bridge.off`, `/etc/jarvis/permissions.conf`, `/var/log/jarvisd.log`) and sends requests through `/var/jarvis/control`.
- `bgview.fi` builds the scene (status, last activity, server, pairing code with expiry, permissions, buttons).
- `../bridgegui.fi` is the entry point: `bridgegui` (window), `bridgegui status`, `bridgegui send <verb>`.

jarvisd side: `kernel/app/jarvisd/jdcontrol.fi` consumes the verbs `off`, `on`, `disconnect`, `repair` and publishes `/var/jarvis/link`.

Gate: `tools/bridgegui/run.sh`.
