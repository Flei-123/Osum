# clipapps

Guest gate for copy and paste in the text fields of scene programs (`kernel/user/fuiscene/fsclip.fi`, `fsfieldmenu.fi`).

- `run.sh [odb-image]`: boots an ODB=1 image (builds its own, with `scenedemo` and `notepad` added), signs in and runs
  `widgetdemo`, `scenedemo` and `notepad` as the session user: keys between two programs, the right-click menu, a secret
  field, an empty and an overlong UTF-8 clipboard, the dialog field, the memo and the editor.
- `CLIPAPPS_ONLY=edges,dialog_field` runs single scenarios. Needs `tools/fuilayout/drive.py`. Run through `/root/jarvis/bin/heavy`.
