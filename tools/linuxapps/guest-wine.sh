echo "WINE start"
export LC_ALL=C.UTF-8 HOME=/root TERM=xterm XDG_RUNTIME_DIR=/tmp LANG=C WINEDEBUG=-all WINEPREFIX=/tmp/pfx PATH=/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin
mkdir -p /tmp /root
uptime_now() { read u _ < /proc/uptime; echo "$u"; }
t() {
    n=$1; want=$2; shift 2
    echo "WINE $n begin"
    t0=$(uptime_now)
    timeout ${WINE_TMO:-240} "$@" > /tmp/o.$n 2>&1 < /dev/null
    rc=$?
    echo "WINE-TIME $n $t0 $(uptime_now)"
    if [ $rc -eq 0 ] && grep -q -- "$want" /tmp/o.$n; then echo "WINE-RESULT $n ok"; else echo "WINE-RESULT $n red rc=$rc want=$want"; fi
    grep -a -v preloader /tmp/o.$n | head -${WINE_LINES:-150}
}
echo "WINE prefix begin"
p0=$(uptime_now)
WINEDEBUG=-all timeout ${WINE_BOOT_TMO:-1200} /usr/bin/wine64 wineboot --init > /tmp/o.prefix 2>&1 < /dev/null
timeout ${WINE_BOOT_TMO:-1200} /usr/bin/wineserver -w
echo "WINE-TIME prefix $p0 $(uptime_now)"
if [ -f /tmp/pfx/drive_c/windows/system32/ws2_32.dll ]; then echo "WINE-RESULT prefix ok"; else echo "WINE-RESULT prefix red"; fi
t version wine-11 /usr/bin/wine --version
t server-version "Wine 11.0" /usr/bin/wineserver --version
t console-echo hello-from-wine env WINEDEBUG=err+all,warn+virtual,warn+winstation,warn+section,warn+server /usr/bin/wine64 cmd /c echo hello-from-wine
t mingw-hello hello-from-mingw env WINEDEBUG=err+all /usr/bin/wine64 /usr/share/wine/hello.exe
t mingw-hello32 hello-from-mingw env WINEDEBUG=err+all /usr/bin/wine64 /usr/share/wine/hello32.exe
t fixed-base32 hello-from-mingw env WINEDEBUG=err+all /usr/bin/wine64 /usr/share/wine/fixed32.exe
t msi-install msi-rc=0 env WINEDEBUG=err+all sh -c '/usr/bin/wine64 msiexec /i Z:\\usr\\share\\wine\\hello.msi /qn; echo msi-rc=$?'
t msi-run hello-from-mingw env WINEDEBUG=err+all /usr/bin/wine64 'C:\Program Files (x86)\OrientHello\hello32.exe'
echo FX-END
