# Runs inside xterm: one typed line, then one mouse click read back as the terminal reports it.
B=/bin/busybox
LOG=/tmp/x11-probes.log
echo "PROBE xterm window" >> $LOG
read -r line
echo "PROBE xterm typed=$line" >> $LOG
$B stty raw -echo
# xterm mouse tracking: a click arrives as ESC [ M button column row
printf '\033[?1000h'
echo "PROBE xterm tracking" >> $LOG
report=$($B dd bs=1 count=6 2> /dev/null | $B od -An -tx1 | $B tr -d '\n')
echo "PROBE xterm mouse=$report" >> $LOG
$B sleep 100000
