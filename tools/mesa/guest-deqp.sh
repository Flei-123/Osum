export HOME=/root XDG_RUNTIME_DIR=/tmp EGL_PLATFORM=surfaceless
mkdir -p /tmp/lib
ln -s /usr/lib/libEGL.so.1 /tmp/lib/libEGL.so
ln -s /usr/lib/libGLESv2.so.2 /tmp/lib/libGLESv2.so
export LD_LIBRARY_PATH=/tmp/lib
cd /deqp
echo "DEQP begin"
dmesg 2>/dev/null | grep -a -i -E "virgl|virtio_gpu|drm" | head -n 6 | sed "s/^/DEQPK /"
[ -x ./fbprobe ] && ./fbprobe 2>&1 | sed 's/^/DEQPB /'
[ -x ./glprobe ] && EGL_LOG_LEVEL=debug LIBGL_DEBUG=verbose ./glprobe 2>&1 | sed 's/^/DEQPP /'
while read -r api pattern; do
    [ -n "$api" ] || continue
    out=/tmp/deqp-run.out
    timeout ${DEQP_GROUP_TIMEOUT:-150} ./deqp-$api --deqp-surface-type=fbo --deqp-gl-config-name=${DEQP_CONFIG:-rgba8888d24s8} --deqp-log-filename=/tmp/deqp.qpa --deqp-log-images=disable --deqp-log-shader-sources=disable --deqp-case="$pattern" > $out 2>&1
    rc=$?
    [ $rc -ne 0 ] && { head -n 3 $out; tail -n 6 $out; } | sed 's/^/DEQPO /'
    awk -v group="$pattern" -v rc=$rc '
        /^Test case / { started++; name=$0; sub(/^Test case .?/, "", name); sub(/.?\.\.$/, "", name); open=1; next }
        /^  (Pass|Fail|NotSupported|QualityWarning|CompatibilityWarning|InternalError|Crash|Timeout|ResourceError|Waiver) / {
            kind=$1; count[kind]++; open=0
            if (kind != "Pass" && kind != "NotSupported" && kind != "QualityWarning" && kind != "CompatibilityWarning" && kind != "Waiver") print "DEQPF " kind " " name
            next }
        END {
            if (open && rc == 143) count["Cut"]++
            else if (open) { print "DEQPF Crash " name; count["Crash"]++ }
            printf "DEQPG %s rc=%d started=%d pass=%d fail=%d notsupported=%d qualitywarning=%d compatwarning=%d cut=%d crash=%d internalerror=%d timeout=%d resourceerror=%d\n", group, rc, started, count["Pass"], count["Fail"], count["NotSupported"], count["QualityWarning"], count["CompatibilityWarning"], count["Cut"], count["Crash"], count["InternalError"], count["Timeout"], count["ResourceError"] }' $out
    grep -a -m3 -E "error|Error|cannot|failed" $out | grep -a -v "^Test case" | head -3 | sed 's/^/DEQPE /'
done < /etc/deqp-groups.txt
echo "DEQP renderer"
./deqp-gles2 --deqp-surface-type=fbo --deqp-gl-config-name=${DEQP_CONFIG:-rgba8888d24s8} --deqp-case="dEQP-GLES2.info.*" --deqp-log-filename=/tmp/info.qpa > /tmp/info.out 2>&1
grep -a -o -E "GL_(RENDERER|VERSION|VENDOR)[^<]*|<Text>[^<]*" /tmp/info.qpa | head -8 | sed 's/^/DEQPI /'
echo FX-END
