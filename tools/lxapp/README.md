# tools/lxapp

QEMU gate `lxapp` for the generic Linux-app launcher (`kernel/user/lxapp.fi`, `lxrun.fi`): install from parts, start as
the session user, stop, tampered package. It also holds the rule that all Linux apps (Firefox included) share one
session `wayd` (`kernel/user/waydsession.fi`): starting or closing one app must not replace or end it.

Run: `bash tools/lxapp/run.sh` (stub binaries, no Linux runtime needed).
