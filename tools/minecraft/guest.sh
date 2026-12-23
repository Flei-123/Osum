# Runs inside OrientOS: the window probe on Mojang's Java runtime and LWJGL, on glibc and Wayland.
export HOME=/root XDG_RUNTIME_DIR=/tmp WAYLAND_DISPLAY=/tmp/wayland-0 LIBGL_ALWAYS_SOFTWARE=1
busybox mkdir -p /root
P=/opt/probe
CP=$P/classes$(for jar in $P/libraries/*.jar; do printf ':%s' "$jar"; done)
$P/jre/bin/java -XX:+UseSerialGC -Xmx512m -XX:-UsePerfData -Dorg.lwjgl.util.Debug=true --enable-native-access=ALL-UNNAMED -cp "$CP" WindowProbe ${PROBE_SECONDS:-60} 2>&1
echo "PROBE exit $?"
echo FX-END
