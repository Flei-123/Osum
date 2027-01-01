unset u; n=; s=value
echo ${u-unset} ${u:-colon} ${n-x}. ${n:-empty} ${s:-no}
echo ${u+set}. ${n+set} ${n:+ne}. ${s:+alt}
echo ${a=assigned} $a ${n:=filled} $n
p=/usr/lib/x/file.tar.gz
echo ${p#*/} ${p##*/} ${p%.*} ${p%%.*} ${p%/*}
echo "${p##*.}" ${#p} "${p#"/usr"}" ${s%%[aeu]*}
echo "${u:-a   b}" ${u:-c   d}
echo ${u:-${s}-nest} "${s:+"q $s"}"
set -- one two three four five six seven eight nine ten
echo $1 $10 ${10} $# ${#1}
shift 2; echo $1 $#
false; echo $?; true; echo $?
f() { echo "$0" | grep -c . ; }; f
(unset z; : ${z?oops}) 2>/dev/null; echo $?
