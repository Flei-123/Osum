# kernel/user/fuiscene/lookfile

The device stylesheet `/etc/style.fss`: the part of the look a theme (also one from the theme store) replaces. The sheets
in `../page/*.fss` are compiled in and stay as the ground; the file is laid over them by the same rule as a `.theme` file:
what it does not name stays, and without a valid file only the built-in look remains.

Format: fss rules in sections `/* @dark */`, `/* @light */`, `/* @dark-strong */`, `/* @light-strong */`; rules before the
first marker apply to all. It is a sheet of its own beside `<id>.theme` because the theme format has no key for a file and
refuses unknown keys, and a list of keys cannot carry rules.

A file is taken as a whole or not at all: at most 16 KiB, printable ASCII, only the classes, properties, variables and
colour functions the built-in sheets use (no `url`, path or `@`), no `display`/`opacity`, text 4.5:1 on the solid colour and
on the glass over mid grey.

- `lookfile.fi` reads the file (once per theme change) · `lookcheck.fi` the whole check
- `lookwords.fi` allowed words · `lookcontrast.fi` text pairs · `lookcolor.fi` colours · `lookscan.fi` bytes and sections

Callers: `../page/pagesheet.fi`. Gate: `tools/shellglass`.
