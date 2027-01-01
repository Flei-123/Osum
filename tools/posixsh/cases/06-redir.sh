echo one > f; echo two >> f; cat < f
ls /nonexist 2>/dev/null; echo $?
ls /nonexist > err 2>&1; wc -l < err
{ echo out; echo err >&2; } 2>&1 | sort
x=world; cat <<END
hello $x $(echo sub) $((1+1)) \$x "quotes" 'single'
END
cat <<'END'
raw $x `no`
END
cat <<-END
	tabbed $x
	END
cat <<A; cat <<B
first
A
second
B
exec 3> three; echo via3 >&3; exec 3>&-; cat three
echo keep > k; exec < k; read line; echo got $line
: > empty; [ -s empty ] || echo empty
set -C; echo x 2>/dev/null > f; echo $?; echo y >| f; cat f; set +C
rm -f f err three k empty
