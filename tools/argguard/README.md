Host lint: a required-argument check (`${N:?...}`) must not sit inside `$( )`, where it cannot stop the script
and a later `rm -rf "$DIR/..."` runs with an empty `DIR`. Entry point: `run.sh` (gate `argguard`).
