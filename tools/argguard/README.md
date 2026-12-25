Host lint for shell mistakes that surface late. `run.sh` (gate `argguard`) checks two rules:
a required-argument check (`${N:?...}`) must not sit inside `$( )`, where it cannot stop the script
and a later `rm -rf "$DIR/..."` runs with an empty `DIR`; and (`unbound.py`) a `set -u` script must not
read a variable it never assigns, or it dies in the very branch that reports a failure.
