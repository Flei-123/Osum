echo "TO start"
export HOME=/root
mkdir -p /root /tmp
PEER=10.0.2.2
# Only the rows have a colon. A shell read loop costs one traced poll per byte and outlasts the run on a full table.
count_rows() { grep -c : /proc/net/tcp; }
pids=""
i=0
# One silent fifo keeps every nc's stdin open: one process per connection, opened in bursts (the table has 1024 slots).
mkfifo /tmp/hold
exec 9<> /tmp/hold
while [ $i -lt @CONNS@ ]; do
    nc $PEER @PORT@ <&9 > /dev/null 2>&1 &
    pids="$pids $!"
    i=$((i + 1))
    [ $((i % 32)) -eq 0 ] && sleep 1
done
sleep 3
echo "TO-OPEN rows=$(count_rows)"
echo "TO-BLACKHOLE"
sleep 4
for p in $pids; do kill $p; done
sleep 2
echo "TO-CLOSED rows=$(count_rows)"
nc -w 4 $PEER @PORT@ < /dev/null > /tmp/new1.txt 2>&1 &
sleep 1
echo "TO-NEW1 rows=$(count_rows) msg=$(cat /tmp/new1.txt)"
sleep 5
sleep 25
nc -w 4 $PEER @PORT@ < /dev/null > /tmp/new2.txt 2>&1 &
sleep 1
echo "TO-NEW2 rows=$(count_rows) msg=$(cat /tmp/new2.txt)"
sleep 5
echo "TO-END"
