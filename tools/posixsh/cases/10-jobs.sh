sleep 0.1 & p=$!; echo bg; wait $p; echo $?
(exit 3) & wait $!; echo $?
true & false & wait; echo $?
x=$(exit 5); echo $?
echo $(echo nested $(echo deeper $(echo deepest)))
yes | head -2
set -u; echo ${undefined-ok}
nounset() { echo $not_there; }; (nounset) 2>/dev/null || echo unset-caught
exec echo replaced
echo never
