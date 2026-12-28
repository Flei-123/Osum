# tools/storeapps

Gate `storeapps`: each program that is not part of the delivered image (`tools/pkginv/plan.tsv`) is packaged like a
release, installed in a QEMU guest, executed and removed.

- `run.sh` -- entry point; `STOREAPPS_OUT=<file>` keeps the serial log. The program start is headless (no window
  server), so it proves that the packaged binary loads and runs, not what it draws.

It also checks the missing-program hint: `open <file>` without its program asks `msgbox --get <app>` (stood in for by
`echo`, there is no surface), with the program installed it does not.
