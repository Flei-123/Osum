trap 'echo bye $?' EXIT
set -e
false || echo survived
if false; then :; fi
x=$(false) || echo assigned-fail
f() { return 1; }; f && echo no; echo still
( false; echo not-printed ) ; echo after
