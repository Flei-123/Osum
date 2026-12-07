# Boot word registry

One `words_<group>.fi` per group of kernel command line words. Each file holds the bit
constants (`M_*`) and four parallel tables: `names`, `docs`, `bits`, `meta`.
`kernel/init/bootwords.fi` parses them all (`bootword.parse`) and renders `/proc/bootwords`
(`bootword.render`).

`meta` per word (see `kind.fi`): kind (`FLAG`/`LEAD`), `DEFAULT_ON`, `TEST_ONLY` (a gate or
counter-proof needs it) and exactly one category: `CAT_DEBUG`, `CAT_HWQUIRK`, `CAT_FEATURE`.

Adding a word: add the constant, one entry in each table, bump `COUNT`, and read it with
`kstate.mode_on`. Never add a new numeric `M_*` to `kernel/lib/kstate.fi`; the lint rejects it.
Old words still defined there are listed in `tools/bootwords/adhoc.txt` and move here one group at a time:
define the constant in the group file, alias it in kstate (`const M_X: u64 = words_group.M_X`),
delete the hand-written parse block and the line in `adhoc.txt`.

Callers: `kernel/init/bootwords.fi`, `kernel/lib/bootword.fi`.
Gates: `bootwords` (lint, doc), `bootwordreg` (tables, `/proc/bootwords`).
