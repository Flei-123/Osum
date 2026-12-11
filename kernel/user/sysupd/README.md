# kernel/user/sysupd

Helpers of `settingsd` for the system update (`kernel/user/settingsd.fi`).

- `applystate.fi` -- state/log of a detached `ota system apply` (`/system/sys.apply`), failure reasons for the page.
- `updtray.fi` -- publishes the tray item "update ready, restart needed" through `trayreg` while `/system/sys.stand`
  says `downloaded` or `staged`; the bar draws it (`kernel/user/taskbar/paint/tbpupdate.fi`) and translates the
  `@key:text` tooltip (`kernel/user/trayapps.fi`).

Gates: `osupdate`, `ota`, `updtray` (tools/updtray).
