Host lint for shell mistakes that surface late. `run.sh` (gate `argguard`) checks three rules:
a required-argument check (`${N:?...}`) must not sit inside `$( )`, where it cannot stop the script
and a later `rm -rf "$DIR/..."` runs with an empty `DIR`; and (`unbound.py`) a `set -u` script must not
read a variable it never assigns, or it dies in the very branch that reports a failure;
and `socat` to a QEMU monitor must carry `-t10`, or a busy host loses the command and the guest gets the blame.
Gates also must not demand `STICK_IMG` or unpack `git archive` themselves: `tools/lib/stick-img.sh` and
`tools/lib/oldtree.sh` do that.
