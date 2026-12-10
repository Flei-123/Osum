export HOME=/root XDG_RUNTIME_DIR=/tmp LIBGL_DEBUG=verbose EGL_LOG_LEVEL=debug MESA_DEBUG=1
echo "MESAP begin"
ls /dev/dri
echo "MESAP shots"
timeout ${MESAP_TMO:-70} /usr/bin/kmscube -D /dev/dri/card0 -c 100000 > /tmp/mesap.out 2>&1
echo "MESAP rc=$?"
grep -a "renderer\|OpenGL\|shading language\|MESA\|error\|failed\|virgl" /tmp/mesap.out | grep -v "drirc\|No DRI config\|libEGL debug" | head -${MESAP_LINES:-40}
echo "MESAP fps-run"
t0=$(date +%s)
timeout ${MESAP_TMO:-70} /usr/bin/kmscube -D /dev/dri/card0 -c ${MESAP_FRAMES:-300} > /tmp/mesap-fps.out 2>&1
echo "MESAP fps rc=$? frames=${MESAP_FRAMES:-300} seconds=$(( $(date +%s) - t0 ))"
tail -3 /tmp/mesap-fps.out
echo FX-END
