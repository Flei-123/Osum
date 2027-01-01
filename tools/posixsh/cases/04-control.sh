for i in 1 2 3 4 5; do
    if [ $i = 2 ]; then continue; elif [ $i = 4 ]; then break; else echo i=$i; fi
done
n=0; while true; do n=$((n+1)); [ $n -ge 3 ] && break; done; echo $n
until [ $n = 0 ]; do n=$((n-1)); done; echo $n
for a in x y; do for b in 1 2; do [ $b = 2 ] && continue 2; echo $a$b; done; done
case hello.txt in *.c) echo c;; *.txt|*.md) echo text;; *) echo other;; esac
case "a*b" in "a*b") echo lit;; esac
case abc in "a*") echo wrong;; a[a-c]c) echo bracket;; esac
case 5 in [!0-9]) echo no;; [[:digit:]]) echo digit;; esac
case x in (x) echo paren;; y) echo no;; esac
true && echo t || echo f; false && echo t || echo f
! false && echo negated
{ echo g1; echo g2; } | sort -r
(x=sub; echo $x); echo ${x-unchanged}
if false; then :; fi; echo $?
for w in; do echo never; done; echo $?
