# SPDX-License-Identifier: GPL-2.0-only
# Shim wifi core + heap stub + <harness> as a static host binary; further arguments are compiler flags for the harness.
build_wifi_with() {
    local shim=$1 out=$2 harness=$3 n objs=()
    shift 3
    lkpi_flags "$shim"
    for n in $LKPI_WIFI_SOURCES; do
        "$LKPI_CC" "${LKPI_CFLAGS[@]}" -c "$shim/src/$n.c" -o "$out.$n.o" || return 1
        objs+=("$out.$n.o")
    done
    "$LKPI_CC" "${LKPI_CFLAGS[@]}" "$@" -I"$shim/src" -c "$harness" -o "$out.harness.o" || return 1
    "$LKPI_CC" "${LKPI_CFLAGS[@]}" -c compat/linuxkpi/hosttest/wifi_heap_stub.c -o "$out.heap.o" || return 1
    ld -static -nostdlib -e _start -o "$out" "$out.harness.o" "$out.heap.o" "${objs[@]}"
}

build_wifi() {
    build_wifi_with "$1" "$2" compat/linuxkpi/hosttest/wifi_harness.c
}

# Usage: build_wifi_rtw_sizes <shim> <out> -DRTW_PRIV_BYTES=<n> ... (see wifi_rtw_sizes_harness.c)
build_wifi_rtw_sizes() {
    local shim=$1 out=$2
    shift 2
    build_wifi_with "$shim" "$out" compat/linuxkpi/hosttest/wifi_rtw_sizes_harness.c "$@"
}

build_wifi_rt() {
    local shim=$1 out=$2 n objs=()
    lkpi_flags "$shim"
    for n in $LKPI_WIFI_RT_SOURCES; do
        "$LKPI_CC" "${LKPI_CFLAGS[@]}" -I"$shim/src" -c "$shim/src/$n.c" -o "$out.$n.o" || return 1
        objs+=("$out.$n.o")
    done
    "$LKPI_CC" "${LKPI_CFLAGS[@]}" -I"$shim/src" -c compat/linuxkpi/hosttest/wifi_rt_harness.c -o "$out.harness.o" || return 1
    "$LKPI_CC" "${LKPI_CFLAGS[@]}" -I"$shim/src" -Icompat/linuxkpi/hosttest -c compat/linuxkpi/hosttest/rt_deferred_paths.c -o "$out.deferred.o" || return 1
    "$LKPI_CC" "${LKPI_CFLAGS[@]}" -I"$shim/src" -Icompat/linuxkpi/hosttest -c compat/linuxkpi/hosttest/rt_poll_paths.c -o "$out.poll.o" || return 1
    "$LKPI_CC" "${LKPI_CFLAGS[@]}" -I"$shim/src" -Icompat/linuxkpi/hosttest -c compat/linuxkpi/hosttest/rt_sg_tables.c -o "$out.sgt.o" || return 1
    "$LKPI_CC" "${LKPI_CFLAGS[@]}" -c compat/linuxkpi/hosttest/wifi_heap_stub.c -o "$out.heap.o" || return 1
    ld -static -nostdlib -e _start -o "$out" "$out.harness.o" "$out.deferred.o" "$out.poll.o" "$out.sgt.o" "$out.heap.o" "${objs[@]}"
}

build_heap() {
    local shim=$1 out=$2 n objs=()
    lkpi_flags "$shim"
    for n in $LKPI_HEAP_TEST_SOURCES; do
        "$LKPI_CC" "${LKPI_CFLAGS[@]}" -I"$shim/src" -c "$shim/src/$n.c" -o "$out.$n.o" || return 1
        objs+=("$out.$n.o")
    done
    for n in heap_harness heap_caches; do
        "$LKPI_CC" "${LKPI_CFLAGS[@]}" -I"$shim/src" -Icompat/linuxkpi/hosttest -c "compat/linuxkpi/hosttest/$n.c" -o "$out.$n.o" || return 1
        objs+=("$out.$n.o")
    done
    ld -static -nostdlib -e _start -o "$out" "${objs[@]}"
}
