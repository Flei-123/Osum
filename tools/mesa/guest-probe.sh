export HOME=/root XDG_RUNTIME_DIR=/tmp LIBGL_DEBUG=verbose EGL_LOG_LEVEL=debug MESA_DEBUG=1
run_case() {
    echo "MESAP $1"
    shift
    env "$@" timeout ${MESAP_TMO:-70} /usr/bin/kmscube -D /dev/dri/card0 > /tmp/mesap.out 2>&1
    echo "MESAP rc=$?"
    grep -v "drirc\|No DRI config" /tmp/mesap.out | head -${MESAP_LINES:-40}
}
echo "MESAP begin"
ls /dev/dri
run_case default X=1
run_case virgl MESA_LOADER_DRIVER_OVERRIDE=virtio_gpu
echo FX-END
