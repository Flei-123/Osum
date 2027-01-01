# Guest side of tools/xdgportal/qemu.sh (busybox sh). Markers start with "XD"; the host types into the file dialog
# after "XD <app> dialog".
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
busybox mkdir -p /run /var/log /tmp /home/tester
busybox chmod 1777 /tmp
printf 'gtk says hello\n' > /home/tester/gtk.txt
printf 'electron says hello\n' > /home/tester/electron.txt
busybox chown -R 1000:1000 /home/tester
# The taskbar reports its toasts on the serial line only while this file exists.
: > /etc/uitrace
setsess 1000
taskbar &
busybox sleep 5

wait_for() { # <file> <text> <seconds>
    i=0
    while [ $i -lt $3 ]; do
        busybox grep -qF "$2" $1 2>/dev/null && return 0
        busybox sleep 1
        i=$((i + 1))
    done
    return 1
}

run_app() { # <name> <marker> <dialog wait>
    log=/run/xfx-1000/lx-$1.log
    busybox rm -f $log
    echo "XD $2 start"
    lxapp $1 start
    echo "XD $2 start-rc=$?"
    wait_for $log "XDGDEMO $2 window" $3
    busybox sleep 12
    echo "XD $2 dialog"
    wait_for $log "XDGDEMO $2 picked" 90
    busybox sleep 4
    echo "XD $2 notified"
    busybox sleep 4
    busybox grep -E '^(XDGDEMO|xdg|lx)' $log | busybox sed 's/^/XD log /'
    busybox grep -vE '^(XDGDEMO|portald|wayd)' $log | busybox tail -n 12 | busybox sed 's/^/XD tail /'
    busybox ls /run/xfx-1000 | busybox sed 's/^/XD rundir /'
    lxapp $1 stop
}

# Counter-proof: without portald the same app gets no OrientOS dialog.
busybox mv /bin/portald /bin/portald.off
echo "XD counter start"
lxapp gtkdemo start
wait_for /run/xfx-1000/lx-gtkdemo.log "XDGDEMO gtk window" 60
busybox sleep 10
busybox grep -E '^(XDGDEMO|portald)' /run/xfx-1000/lx-gtkdemo.log | busybox sed 's/^/XD counter-log /'
lxapp gtkdemo stop
busybox mv /bin/portald.off /bin/portald
echo "XD counter done"

run_app gtkdemo gtk 90
run_app elecdemo electron 240
# portald outlives the app that started it, so its lines are in whichever log that app had.
busybox grep -h '^portald' /run/xfx-1000/lx-gtkdemo.log /run/xfx-1000/lx-elecdemo.log | busybox sed 's/^/XD log /'
busybox ls -l /etc/machine-id /run/dbus/system_bus_socket /run/xfx-1000/bus
echo "XD end"
