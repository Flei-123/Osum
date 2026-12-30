#!/bin/sh
# Runs unchanged in the OrientOS and the Linux guest: one cold start, then one warm start as a reference.
export HOME=/root XDG_RUNTIME_DIR=/tmp MOZ_DISABLE_CONTENT_SANDBOX=1 MOZ_DISABLE_SOCKET_PROCESS_SANDBOX=1 MOZ_DISABLE_RDD_SANDBOX=1 MOZ_DISABLE_GMP_SANDBOX=1 MOZ_CRASHREPORTER_DISABLE=1
up() { read u _ < /proc/uptime; echo $u; }
# A local page keeps the network out of the measurement.
echo '<title>cold</title><h1>cold start</h1>' > /tmp/page.html
for run in cold warm; do
    mkdir -p /tmp/p-$run
    echo 'user_pref("gfx.webrender.software", true);' > /tmp/p-$run/user.js
    echo "COLD $run begin t=$(up)"
    ( while [ ! -s /tmp/$run.png ]; do sleep 0.05; done; echo "COLD $run png t=$(up)" ) &
    watcher=$!
    timeout 300 /usr/bin/firefox --headless --screenshot /tmp/$run.png --window-size=1024,768 --profile /tmp/p-$run file:///tmp/page.html > /tmp/$run.log 2>&1
    echo "COLD $run exit rc=$? bytes=$(wc -c < /tmp/$run.png 2>/dev/null) t=$(up)"
    sleep 1
    kill $watcher 2>/dev/null
    if [ -r /proc/bench ]; then grep -a '^blk\.' /proc/bench | sed "s/^/COLDBENCH $run /"; fi
    for p in $(pidof firefox); do kill -9 $p 2>/dev/null; done
    sleep 2
done
echo FX-END
