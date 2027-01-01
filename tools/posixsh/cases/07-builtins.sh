printf 'a b\\c\n' > in; read x y < in; printf '%s|%s\n' "$x" "$y"; read -r x y < in; printf '%s|%s\n' "$x" "$y"
printf '  1 2 3 4  \n' | { read a b; echo "[$a][$b]"; }
printf 'a:b::c\n' | { IFS=: read a b c d; echo "[$a][$b][$c][$d]"; }
printf 'l1\nl2\n' | while read l; do echo "<$l>"; done
printf '%s-%d|%5s|%-5s|%05d|%x %X %o %c %%\n' a 7 ab cd 42 255 255 8 xyz
printf '%.3s|%5.1s|%+d|%i\n' abcdef xyz 5 -3
printf '%s\n' 1 2 3
printf '%b|%b\n' 'a\tb' 'c\0101'
printf '\101\t|\n'
eval 'y="e v"'; echo "$y"; eval echo '$y'
cmd='echo a'; $cmd b
opts=0; while getopts ab:c o -a -b val -cxx arg 2>/dev/null; do echo "$o ${OPTARG-}"; opts=$((opts+1)); done; echo $opts $OPTIND
set -- -x -f file rest; OPTIND=1; while getopts :xf: o; do echo $o=$OPTARG; done; shift $((OPTIND-1)); echo $1
cd /usr; cd /tmp; echo $OLDPWD; cd - >/dev/null; pwd
export E=1; F=2; sh_env() { :; }; env | grep -c '^E=1'
G=tmp env | grep '^G='; echo ${G-gone}
readonly R=1; (R=2) 2>/dev/null; echo $? $R
test 3 -gt 2 -a \( 1 = 2 -o x != y \) && echo compound
[ ! -e /nope ] && [ -d /tmp ] && [ -f /etc/hostname -o -f /etc/hosts ] && [ -x /bin/sh ] && [ -L /bin ] && echo files
[ "" ] || [ -z "" ] && echo empty; [ = = = ] && echo eq; [ ! ] && echo bang
