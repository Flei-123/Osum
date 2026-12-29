busybox mkdir /tmp/guiapps.lock || exit 0
echo "GUIAPP start"
export PATH=/usr/bin:/bin HOME=/root XDG_RUNTIME_DIR=/tmp WAYLAND_DISPLAY=/tmp/wayland-0 FONTCONFIG_FILE=/etc/fonts/fonts.conf GSETTINGS_BACKEND=memory NO_AT_BRIDGE=1 LIBGL_ALWAYS_SOFTWARE=1 XDG_DATA_DIRS=/usr/share
busybox mkdir -p /root /tmp/xdg
IMG=$(busybox find /usr/share/icons/Adwaita -name '*.png' | busybox head -1)
echo "GUIAPP base"
sleep 5
echo "GUIAPP basedone"
while IFS='|' read -r name toolkit category envs cmd wait hold; do
    [ -z "$name" ] && continue
    case "$name" in \#*) continue ;; esac
    cmd=$(echo "$cmd" | busybox sed "s#@IMG@#$IMG#;s#@PDF@#/usr/share/guiapps/sample.pdf#")
    echo "GUIAPP begin $name"
    echo "GUIAPP mem $name before $(busybox grep MemAvailable /proc/meminfo)"
    busybox env $envs $cmd > /tmp/$name.log 2>&1 &
    PID=$!
    i=0
    while [ $i -lt ${wait:-${GUIAPP_WAIT:-40}} ]; do
        sleep 2
        i=$((i + 2))
        busybox kill -0 $PID 2>/dev/null || break
        busybox cat /proc/$PID/maps > /tmp/$name.maps 2>/dev/null
    done
    echo "GUIAPP shot $name"
    echo "GUIAPP mem $name running $(busybox grep MemAvailable /proc/meminfo)"
    sleep 4
    echo "GUIAPP keys $name"
    # must cover the host's steps file for this app; the guest cannot see when the host is done
    sleep ${hold:-8}
    echo "GUIAPP shot2 $name"
    sleep 4
    if busybox kill -0 $PID 2>/dev/null; then echo "GUIAPP alive $name"; else wait $PID; rc=$?; echo "GUIAPP exited $name rc=$rc"; if [ $rc -ge 128 ]; then echo "GUIAPP maps $name: $(busybox tr '\n' '|' < /tmp/$name.maps | busybox head -c 6000)"; fi; fi
    busybox kill $PID 2>/dev/null
    sleep 2
    busybox kill -9 $PID 2>/dev/null
    echo "GUIAPP log $name: $(busybox tail -c 3000 /tmp/$name.log | busybox tr '\n' ' ')"
    echo "GUIAPP files $name: $(busybox find /root /tmp -maxdepth 2 -name 'probe*' | busybox tr '\n' ' ')"
    # documents leave the guest as base64 so the host can open them
    for f in /root/probe*.docx; do
        [ -f "$f" ] && echo "GUIAPP docx $name: $(busybox base64 "$f" | busybox tr -d '\n')" && busybox rm "$f"
    done
    echo "GUIAPP end $name"
done < /etc/guiapps.conf
echo FX-END
