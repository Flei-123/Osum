#!/usr/libexec/winerun/busybox sh
# Every tool is spelled `busybox <applet>`: the system's own /bin/grep and friends take other options.
# The system has no BusyBox, so the Wine package carries its own.
busybox() { /usr/libexec/winerun/busybox "$@"; }
export WINEPREFIX=${WINEPREFIX:-$HOME/.wine}
export WAYLAND_DISPLAY=${WAYLAND_DISPLAY:-/tmp/wayland-0}
template=${WINE_PREFIX_TEMPLATE:-/opt/pfx-template}
log=${WINERUN_LOG:-/tmp/winerun-explorer.log}
pidfile=$WINEPREFIX/.winerun-explorer.pid
driver_wait=${WINERUN_DRIVER_WAIT:-240}
settle=${WINERUN_SETTLE:-12}
app_debug=${WINEDEBUG:--all}

[ -d "$WINEPREFIX" ] || { [ -d "$template" ] && busybox cp -dR "$template" "$WINEPREFIX"; }
[ -d "$WINEPREFIX" ] && busybox stat -c %Y /usr/share/wine/wine.inf > "$WINEPREFIX/.update-timestamp"

explorer_alive() {
    [ -s "$pidfile" ] && kill -0 "$(busybox cat "$pidfile")" 2> /dev/null
}

start_explorer() {
    WINEDEBUG=${WINERUN_EXPLORER_DEBUG:-err+all,+loaddll} /usr/bin/wine64 explorer /desktop > "$log" 2>&1 < /dev/null &
    echo $! > "$pidfile"
    waited=0
    while [ "$waited" -lt "$driver_wait" ]; do
        busybox grep -a -q -E 'winewayland|waylanddrv' "$log" && break
        busybox sleep 2
        waited=$((waited + 2))
    done
    echo "winerun: driver wait ${waited}s"
    busybox sleep "$settle"
}

explorer_alive || start_explorer
# msiexec reads a leading slash as a switch, so it needs the Windows spelling of the path.
case ${1:-} in
    *.[mM][sS][iI]) set -- msiexec /i "$(WINEDEBUG=-all /usr/bin/winepath -w "$1")" ;;
esac
WINEDEBUG=$app_debug exec /usr/bin/wine64 "$@"
