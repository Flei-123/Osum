X="a  b"; printf '[%s]' $X "$X" '$X' "\$X" a\ b; echo
e=; printf '[%s]' $e "$e" '' x$e; echo
IFS=:; v="a::b:"; printf '[%s]' $v; echo; IFS=" :"; v="a : b  c"; printf '[%s]' $v; echo; unset IFS
set -- "p q" r; printf '[%s]' $@; echo; printf '[%s]' "$@"; echo; printf '[%s]' "$*"; echo; printf '[%s]' "pre$@post"; echo
set --; printf '[%s]' "$@" x; echo; echo $# "${#}"
printf '%s|' "a\\b" 'c\d' "e\"f" g\"h "i\$j" "k\nl"; echo
echo back`echo tick`ed "$(echo 'a   b')" $(echo 'a   b')
echo "$(echo ")")" $(case a in a) echo in;; esac)
echo a \
b
echo "c
d"
echo ~ ~/x a~ "~"
