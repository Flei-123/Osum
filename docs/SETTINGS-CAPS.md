# Settings capabilities: operable only what the device can do

Rule (Boss, 16.12.2026): a Settings control is only operable when the device or driver can really do what it says. Without the
interface the control is **greyed out** and its row says **why** ("Not available on this device – no touchpad detected").
Nothing is ever stored silently, and "Saved" / "Applied" is only shown when the bus or the hardware confirmed it.

## One source: `lib/shell/hwcaps.fi`

Every capability is one bit `CAP_*`; `hwcaps.why(cap)` returns `WHY_OK` or the reason code, `hwcaps.available(cap)` is the yes/no.

| cap | meaning | source |
|---|---|---|
| battery, backlight, net, audio, bt | the five cheap ones (also in `snapshot()`/`changed()`) | PG_BATPRESENT+VALID, DG_BACKLIGHT_HW, NETGET, A_READY, /dev/btctl |
| lid | lid switch | PG_LIDOK |
| touchpad, touchscreen, pointer | input devices | `hid<N> kind=` lines of /proc/inputdevs, `ps2 present=` of /proc/inputdiag |
| wifi, eth | adapter type | `driver=bound` in /proc/wlan, uplink kind of NETGET |
| sleep | firmware offers S3 or suspend-to-idle (else only screen off) | `mode` of /proc/sleep |
| profile | CPU can change performance | PG_READY + PG_CAPS (EIST/Turbo/HWP) |
| gfx, night, gamma | graphics driver / colour ramp | DG_READY, DG_GAMMA readable |
| mic | capture device | A_CAPREADY |
| multihead | two or more displays | DG_COUNT >= 2 |
| charge-limit | battery charge threshold | no kernel interface yet: always `WHY_NO_INTERFACE` |

Reason codes: `WHY_NO_DEVICE`, `WHY_NO_DRIVER`, `WHY_NO_INTERFACE`, `WHY_NOT_SUPPORTED`. The text of every capability is the catalogue key `caps.why.<name>`
(`locale/*/messages`). The slow sources (/proc text) are re-read by `hwcaps.refresh()`, called once per scene build (`setcaps.begin_page`).

## One mechanism in the app: `kernel/user/settings/setcaps.fi`

- Manifest pages (`kernel/user/settings.d/builtin.settings`): a line `needs <cap>` (or `free` = needs nothing, on purpose) in front of every operable `field`.
  The shared builder `setsyspkg.man_field` greys the control and adds the reason line.
- Hand-built pages: `setcapmap.fi` (`setcapin.fi`, `setcapnet.fi`, `setcapsys.fi`) maps a widget id to a capability mask (several bits = all needed);
  the page calls `setcaps.check(id)` after building the control and `setcaps.sub_for_id(id, sub)` so the reason replaces the sub line.
- `setclick.handle` refuses every click on a greyed id (second belt) and shows `caps.not_saved`.
- Each greyed control prints `settings: caps off id=<n> cap=<name> why=<text>`; `tools/settingscaps` reads these.

## Gate

`tools/settingscaps` (host only): static classification of every manifest field and widget id, preview pages without hardware (greyed + reason) and with
`fake=all` (nothing greyed), counter-proofs on planted mutants and the old tree. Host preview fake hardware: `tools/settingspreview/README.md`.
