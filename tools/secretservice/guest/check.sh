# busybox sh check.sh <name> <file> same <expected file> | empty | has <extended regex> | lacks <extended regex>
# Compares in the guest, so that the serial log never carries a secret ("no secrets in logs" is one of the checks).
result=bad
case $3 in
same) busybox cmp -s "$2" "$4" && result=ok ;;
empty) [ -e "$2" ] && [ ! -s "$2" ] && result=ok ;;
has) busybox grep -qE "$4" "$2" && result=ok ;;
lacks) [ -e "$2" ] && ! busybox grep -qE "$4" "$2" && result=ok ;;
esac
echo "SS $result $1"
[ $result = ok ] || busybox head -c 400 "$2" | busybox sed 's/^/SS got /'
