# A substitution inside a command that a child will become keeps all its commands.
/bin/echo $(/bin/echo a; /bin/echo b) | cat
/bin/echo $(/bin/echo c; /bin/echo d) & wait
{ /bin/echo e; /bin/echo f; } | cat
/bin/echo g | /bin/cat "$(/bin/echo /dev/stdin; /bin/true)"
