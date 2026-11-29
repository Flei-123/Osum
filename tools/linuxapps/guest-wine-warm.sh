echo "WINE start"
export LC_ALL=C.UTF-8 HOME=/root TERM=xterm XDG_RUNTIME_DIR=/tmp LANG=C WINEPREFIX=${WARM_PREFIX:-/opt/pfx} WINEDEBUG=${WARM_DEBUG:--all} PATH=/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin
mkdir -p /tmp /root
[ -n "${WARM_KEEP_STAMP:-}" ] || busybox stat -c %Y /usr/share/wine/wine.inf > "$WINEPREFIX/.update-timestamp"
read t0 _ < /proc/uptime
echo "WINE-WARM begin t=$t0"
timeout ${WARM_TMO:-900} /usr/bin/wine64 cmd /c echo warm-ok > /tmp/warm.log 2>&1 < /dev/null
echo "WINE-WARM rc=$? $(grep -a -c warm-ok /tmp/warm.log)"
read t1 _ < /proc/uptime
echo "WINE-WARM end t=$t1"
if [ "${WARM_LINES:-0}" -gt 0 ]; then
    grep -a -v preloader /tmp/warm.log | grep -a -E "${WARM_GREP:-.}" | cut -c1-${WARM_COLS:-170} | head -${WARM_LINES}
fi
echo FX-END
