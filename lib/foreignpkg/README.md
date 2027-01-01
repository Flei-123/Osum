# lib/foreignpkg

Install a foreign `.deb` or type 2 AppImage for one user, on the device (`docs/FOREIGN-APPS.md`).

| file | job |
|---|---|
| `judge.fi` | which archive entries are refused (`..`, absolute, devices, set-id, escaping links) |
| `package.fi` | inspect (kind, name, version, origin, size) without writing; unpack |
| `userdir.fi` | `<base>/<name>/{root/, origin.meta}`: staged install and uninstall |

Caller: `kernel/user/foreigninst.fi` (confirm window). Gate: `bash tools/foreignpkg/run.sh`
(`FOREIGNPKG_MUTANT=1` must fail). Maintainer scripts are never unpacked or run.

Open: starting an installed program as the session user, start menu entry, the `.deb`/`.appimage`
handler and the image build list. Until a start path exists the program is not shipped.
