echo "WINE start"
export LC_ALL=C.UTF-8 HOME=/root TERM=xterm XDG_RUNTIME_DIR=/tmp LANG=C WINEPREFIX=/opt/pfx PATH=/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin
mkdir -p /tmp /root
fnr() { read o f m < /proc/sys/fs/file-nr; echo "WINE-NP fnr $1 open=$o max=$m"; }
stamp() { read up _ < /proc/uptime; echo "WINE-NP $1 t=$up"; }
servers() { busybox ps | busybox grep -a -c '[w]ineserver'; }
fatal_check() {
    if grep -a -q 'Assertion failed' /tmp/ex.log /tmp/np.log 2> /dev/null; then
        echo "WINE-NP FATAL wineserver assertion, servers=$(servers)"
        grep -a -h 'Assertion failed' /tmp/ex.log /tmp/np.log 2> /dev/null | head -3
        echo FX-END
    fi
}
export WAYLAND_DISPLAY=/tmp/wayland-0 WINEDEBUG=${NP_DEBUG:-err+all} WINERUN_LOG=/tmp/ex.log WINERUN_SETTLE=${NP_EXPLORER_SETTLE:-12} WINERUN_DRIVER_WAIT=${NP_EXPLORER_WAIT:-240}
stamp launch
timeout ${NP_RUN:-420} busybox sh /usr/bin/winerun notepad > /tmp/np.log 2>&1 < /dev/null &
wpid=$!
( while true; do sleep ${NP_TICK:-30}; stamp tick; fnr tick; echo "WINE-NP servers=$(servers)"; fatal_check; busybox ps | busybox grep -a -E "wine|services|explorer|notepad|rundll" | busybox grep -a -v grep | busybox cut -c1-100 | busybox tail -n 12; echo "WINE-NP log bytes $(busybox wc -c < /tmp/np.log)"; grep -a -v preloader /tmp/np.log | tail -${NP_TICKLINES:-8}; done ) &
wait $wpid
echo "WINE-NP exit rc=$?"
if [ -f "$WINEPREFIX/drive_c/saved.txt" ]; then
    echo "WINE-NP saved: $(cat "$WINEPREFIX/drive_c/saved.txt")"
else
    echo "WINE-NP saved: missing"
fi
grep -a -v preloader /tmp/np.log | grep -a -E "${NP_GREP:-.}" | tail -${NP_LINES:-60}
echo FX-END
