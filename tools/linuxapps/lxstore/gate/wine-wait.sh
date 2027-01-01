# Waits of the winestore guest; busybox sh, which the Wine package brings along.
#   wait.sh line <text> | installed | run-installed | open <file>
# The app runs as the session user, so its output is in that user's runtime folder.
log=/run/xfx-1000/lx-wine.log
installed="/users/tester/.wine/drive_c/Program Files (x86)/OrientHello/hello32.exe"
limit=1500

wait_until() {
    waited=0
    while [ "$waited" -lt "$limit" ]; do
        "$@" && return 0
        busybox sleep 10
        waited=$((waited + 10))
    done
    echo "wait: gave up after ${limit}s"
    return 1
}

printed() { busybox grep -a -q -- "$1" "$log"; }

case $1 in
    line) wait_until printed "$2" ;;
    installed)
        wait_until test -f "$installed" && echo found=yes
        ;;
    run-installed)
        : > "$log"
        lxapp wine start "$installed"
        wait_until printed hello-from-mingw
        cat "$log"
        ;;
    open)
        : > "$log"
        open "$2"
        wait_until printed hello-from-mingw
        cat "$log"
        ;;
esac
