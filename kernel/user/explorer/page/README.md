# kernel/user/explorer/page

The window page of the file manager as elements (`kernel/user/fuiscene/page`); its look is `explorer.fss`.

- `exppage` the frame, entry point `build` (called by `fuiscene` on every rebuild)
- `expheader` tabs · `expaddress` way back, crumbs, search · `exptools` commands · `explists` sidebar and files ·
  `expstart` start page · `expaside` details · `expfooter` status line
- `expsigns` / `expsigntag` / `expface` the drawn signs: which one, and the coloured tag with a file's ending
- `exptip` tooltip and spoken name of a sign

Nothing here decides anything: keys go to `expmenu`, data comes from `expwork`, `expstartdata`, `exppreview`.
Gate: `tools/explorerdesign` (pixels against the design).
