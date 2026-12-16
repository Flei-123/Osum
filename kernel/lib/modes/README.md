# Boot word registry

One `words_<group>.fi` per group of kernel command line words. Each file holds the bit
constants (`M_*`) and four parallel tables: `names`, `docs`, `bits`, `meta`.
`kernel/init/bootwords.fi` parses them all (`bootword.parse`) and renders `/proc/bootwords`
(`bootword.render`).

`meta` per word (see `kind.fi`): kind (`FLAG`/`LEAD`), `DEFAULT_ON`, `TEST_ONLY` (a gate or
counter-proof needs it) and exactly one category: `CAT_DEBUG`, `CAT_HWQUIRK`, `CAT_FEATURE`.

Adding a word: add the constant, one entry in each table, bump `COUNT`, and read it with
`kstate.mode_on`. Never add a new numeric `M_*` to `kernel/lib/modes/modeadhoc.fi`; the lint rejects it.
Old words still defined in `modeadhoc.fi` are listed in `tools/bootwords/adhoc.txt` and move here one group at a time:
define the constant in the group file, point every reader at it (`words_group.M_X`, plus
`import lib.modes.words_group`), delete the hand-written parse block and the line in `adhoc.txt`.
Readers never go through `kstate` for registry words: kstate holds no aliases.

Words that disturb the serial log or hold the machine (`serhold`, `serholdsti`, `serwiden`, `nowirelock`, `s3rtc`) and words starting with the
lead word `usb` (`usbloss`, `usblossff`, `usbnorescan`, `usbtrace`, `usbstall`) and numeric bitmask words (`iwlrt=`) stay handwritten in `kernel/init/bootwords_store.fi` and `kernel/init/bootwords_hw.fi`: the `bootwordreg` gate boots with every
registry word at once and parses the serial line and the resulting bit map.

Groups (named after the subsystem that reads the word): iwl, wlan, net, drvstore, usb, blk, bt, wach, vgpu, intelgpu, boot, mem, ipc, display, input (HID/I2C), vmsvga, hotkey (EC, Fn keys), crypto, proc (handles, async, eBPF, permissions), sched, vfs, acpi (AML, events), sleep (S3, sleep and hibernate images), power, mm, crash, hid (USB/HID bring-up), wm (window manager, widgets, tiling, accessibility), audio (audio drivers, mixer, self-tests).

Callers: `kernel/init/bootwords.fi`, `kernel/lib/bootword.fi`.
Gates: `bootwords` (lint, doc), `bootwordreg` (tables, `/proc/bootwords`).
