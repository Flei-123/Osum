# busybox sh wait.sh <file> <extended regex> <seconds>: returns when the file has a matching line or the time is up.
i=0
while [ $i -lt "$3" ]; do
    busybox grep -qE "$2" "$1" 2>/dev/null && exit 0
    busybox sleep 1
    i=$((i + 1))
done
echo "SS timeout: $2"
exit 1
