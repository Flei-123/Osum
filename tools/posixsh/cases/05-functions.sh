v=global
f() { local v=inner; g; echo "f $v"; }
g() { echo "g $v"; v=changed; }
f; echo $v
r() { return ${1:-0}; }; r 4; echo $?; r; echo $?
fact() { if [ $1 -le 1 ]; then echo 1; else echo $(( $1 * $(fact $(($1-1))) )); fi; }; fact 5
count() { echo $#; }; count a "b c" d
set -- keep; h() { set -- other; echo $1; }; h; echo $1
p() { cat; }; echo piped | p
q() ( cd /; pwd ); cd /tmp; q; pwd
out() { echo to-file; }; out > of; cat of; rm of
type f | head -1 >/dev/null; command -v f; command -v cat >/dev/null && echo found; command -v nosuch; echo $?
unset -f f; f 2>/dev/null; echo $?
