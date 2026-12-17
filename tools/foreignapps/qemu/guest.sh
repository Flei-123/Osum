# Runs under busybox sh inside the Osum guest (started by boot.sh). Every step prints a "FA ..." marker
# that gate.sh checks on the serial log. Packages are staged by the real /bin/lxapp, like stored does.
RT=runtime-glibc-debian13
APP=galculator
export HOME=/root XDG_RUNTIME_DIR=/tmp WAYLAND_DISPLAY=/tmp/wayland-0 FONTCONFIG_FILE=/etc/fonts/fonts.conf
export GSETTINGS_BACKEND=memory NO_AT_BRIDGE=1 LIBGL_ALWAYS_SOFTWARE=1 XDG_DATA_DIRS=/usr/share GDK_BACKEND=wayland
busybox mkdir -p /root/.config /tmp/xdg

# The 85 MB runtime takes ~15 min on a loaded host (2069 files through the guest fs), hence the long wait.
# The status word can read "failed" while a big install still runs (pid lookup of the forked job), so only the
# marker file ends the wait; a failure shows up as a timeout and the install log is printed.
wait_installed() {
    i=0
    while [ ! -e /usr/share/lx/$1.installed ] && [ $i -lt ${FA_INSTALL_WAIT:-3000} ]; do
        sleep 2; i=$((i + 2))
    done
    [ -e /usr/share/lx/$1.installed ] || echo "FA install log: $(busybox tail -n 5 /var/log/xfx.log | busybox tr '\n' '|')"
    [ -e /usr/share/lx/$1.installed ]
}

echo "FA begin"
busybox cp /apps/$APP.osp/lx.files /tmp/app.files
busybox cp /apps/$RT.osp/lx.files /tmp/rt.files
echo "FA files app=$(busybox wc -l < /tmp/app.files) runtime=$(busybox wc -l < /tmp/rt.files)"

# 1. the app alone: it must say which runtime is missing, not crash
/bin/lxapp $APP install
wait_installed $APP && echo "FA app-installed" || echo "FA app-install-FAILED"
echo "FA noruntime: $(/bin/lxapp $APP start 2>&1 | busybox head -1)"

# 2. the runtime (a real 80+ MB payload)
/bin/lxapp $RT install
wait_installed $RT && echo "FA runtime-installed" || echo "FA runtime-install-FAILED"
echo "FA loader: $(busybox ls /lib64/ld-linux-x86-64.so.2 2>&1)"
echo "FA withruntime: $(/bin/lxapp $APP start 2>&1 | busybox head -1)"

# 3. the window
/usr/bin/$APP > /tmp/app.log 2>&1 &
APID=$!
sleep ${FA_PAINT_WAIT:-40}
echo "FA window-wait"
sleep 10
echo "FA shot"
sleep 6
if busybox kill -0 $APID 2>/dev/null; then echo "FA alive"; else wait $APID; echo "FA exited rc=$?"; fi
echo "FA log: $(busybox head -c 1500 /tmp/app.log | busybox tr '\n' ' ')"
busybox kill $APID 2>/dev/null; sleep 2; busybox kill -9 $APID 2>/dev/null

# 4. uninstall: nothing may stay behind
echo "FA uninstall begin"
/bin/lxapp $APP uninstall; echo "FA app-uninstalled rc=$?"
/bin/lxapp $RT uninstall; echo "FA runtime-uninstalled rc=$?"
sleep 3
left=0
for list in /tmp/app.files /tmp/rt.files; do
    while read -r f; do [ -n "$f" ] && { [ -e "/$f" ] || [ -L "/$f" ]; } && left=$((left + 1)); done < $list
done
echo "FA left=$left"
echo "FA markers: $(busybox ls /usr/share/lx 2>&1 | busybox tr '\n' ' ')"
echo "FA end"
echo FA-END
