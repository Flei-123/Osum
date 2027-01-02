# Runs every WLCS case in its own process against one wayd; a crash or hang costs only its own case.
export PATH=/usr/bin:/bin
B=/bin/busybox
export LD_LIBRARY_PATH=/usr/lib/wlcs
$B chmod 777 /tmp
WLCS="/usr/lib/wlcs/wlcs /usr/lib/wlcs/wayd_wlcs.so"

start_wayd() {
    wayd /tmp/wayland-0 2000000000 2000000000 > /tmp/wayd.log &
    $B sleep 2
}

start_wayd
if [ -s /etc/wlcs.list ]; then
    $B cp /etc/wlcs.list /tmp/list
else
    $WLCS --gtest_list_tests 2>/dev/null | $B awk '/^[^ ]/ { s = $1 } /^ / { print s $1 }' > /tmp/list
fi
echo "WLCS-TOTAL $($B wc -l < /tmp/list)"
while read -r name; do
    $B timeout 60 $WLCS "--gtest_filter=$name" > /tmp/case.log 2>&1
    rc=$?
    # 77: the integration module refuses touch (the kernel cannot inject it).
    if [ $rc -eq 77 ] || $B grep -q '\[  SKIPPED \]' /tmp/case.log; then
        verdict=SKIP
    elif [ $rc -eq 0 ] && $B grep -q '\[       OK \]' /tmp/case.log; then
        verdict=PASS
    else
        verdict=FAIL
    fi
    echo "WLCS $verdict $rc $name"
    # Without the gtest warnings about mocks, which otherwise push the real failure out of the excerpt.
    [ $verdict = FAIL ] && $B grep -E -A4 ': Failure$|C\+\+ exception| seen | fell ' /tmp/case.log \
        | $B grep -vE '^\[|^$|^--' | $B head -14 | $B sed "s|^|WLCS-WHY $name: |"
    if ! $B pidof wayd > /dev/null; then
        echo "WLCS-WAYD-DIED after $name"
        $B tail -5 /tmp/wayd.log
        start_wayd
    fi
done < /tmp/list
echo FX-END
