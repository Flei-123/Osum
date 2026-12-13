# tools/edtab

Gate `edtab`: Tab / Shift+Tab inside the Editor text field (fUi multi-line field opt-in `accepts_tab`) and the
focus look of the field. `run.sh` boots QEMU, `drive.py` clicks into the field and presses keys through QMP; facts come
from screenshots (caret position, red pixels in the field corners). Counter-proof: a mutant tree without the opt-in.
Code under test: `kernel/user/fuied/fetab.fi`, `kernel/user/fuiscene/fsrun.fi` (`fsctl.ed_owns_tab`), `kernel/user/nedit.fi`.
