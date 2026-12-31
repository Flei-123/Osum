#!/bin/busybox sh
export WINEPREFIX=${WINEPREFIX:-$HOME/.wine}
export WAYLAND_DISPLAY=${WAYLAND_DISPLAY:-/tmp/wayland-0}
template=${WINE_PREFIX_TEMPLATE:-/opt/pfx-template}
log=${WINERUN_LOG:-/tmp/winerun-explorer.log}
pidfile=$WINEPREFIX/.winerun-explorer.pid
driver_wait=${WINERUN_DRIVER_WAIT:-240}
settle=${WINERUN_SETTLE:-12}
app_debug=${WINEDEBUG:--all}

[ -d "$WINEPREFIX" ] || { [ -d "$template" ] && cp -a "$template" "$WINEPREFIX"; }
[ -d "$WINEPREFIX" ] && busybox stat -c %Y /usr/share/wine/wine.inf > "$WINEPREFIX/.update-timestamp"

explorer_alive() {
    [ -s "$pidfile" ] && kill -0 "$(cat "$pidfile")" 2> /dev/null
}

start_explorer() {
    WINEDEBUG=${WINERUN_EXPLORER_DEBUG:-err+all,+loaddll} /usr/bin/wine64 explorer /desktop > "$log" 2>&1 < /dev/null &
    echo $! > "$pidfile"
    waited=0
    while [ "$waited" -lt "$driver_wait" ]; do
        grep -a -q -E 'winewayland|waylanddrv' "$log" && break
        sleep 2
        waited=$((waited + 2))
    done
    echo "winerun: driver wait ${waited}s"
    sleep "$settle"
}

explorer_alive || start_explorer
WINEDEBUG=$app_debug exec /usr/bin/wine64 "$@"
