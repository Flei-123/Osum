# Runs inside OrientOS on Mojang's Java runtime (glibc): the Java probes of the linuxcompat gate, then
# the window probe on Mojang's LWJGL and Wayland.
. /etc/apps-lib.sh
P=/opt/probe
export PATH=$P/jre/bin:$PATH
. /etc/java-probes.sh
export XDG_RUNTIME_DIR=/tmp WAYLAND_DISPLAY=/tmp/wayland-0 LIBGL_ALWAYS_SOFTWARE=1
CP=$P/classes$(for jar in $P/libraries/*.jar; do printf ':%s' "$jar"; done)
$P/jre/bin/java -XX:+UseSerialGC -Xmx512m -XX:-UsePerfData -Dorg.lwjgl.util.Debug=true --enable-native-access=ALL-UNNAMED -cp "$CP" WindowProbe ${PROBE_SECONDS:-60} 2>&1
echo "PROBE exit $?"
echo FX-END
