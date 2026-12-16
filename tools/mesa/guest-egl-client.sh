export HOME=/root XDG_RUNTIME_DIR=/tmp WAYLAND_DISPLAY=$1 EGL_LOG_LEVEL=debug LIBGL_DEBUG=verbose MESA_DEBUG=1
echo "EGLG $2 output"
busybox timeout ${EGLG_RUN:-40} /usr/bin/weston-simple-egl -o > /tmp/egl-$2.out 2>&1
busybox head -n 60 /tmp/egl-$2.out
echo "EGLG $2 end"
