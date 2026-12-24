# Holds the boot script until the session has finished its steps.
B=/bin/busybox
n=0
while ! $B grep -q "X11 session-done" /tmp/x11-probes.log 2> /dev/null && [ $n -lt 900 ]; do
    $B sleep 2
    n=$((n + 1))
done
