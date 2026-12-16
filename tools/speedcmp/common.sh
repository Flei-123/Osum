SPEED_SMP=${SPEED_SMP:-2}
SPEED_MEM=${SPEED_MEM:-1024}
SPEED_RUNS=${SPEED_RUNS:-5}
SPEED_BOOT_TIMEOUT=${SPEED_BOOT_TIMEOUT:-900}
SPEED_KVM=()
[ -w /dev/kvm ] && SPEED_KVM=(-accel kvm -cpu host)

resolve_musl_libc() {
    local ld=${LDSO:-/lib/ld-musl-x86_64.so.1} real
    real=$(readlink -f "$ld" 2>/dev/null || true)
    [ -r "$real" ] || real=/usr/lib/x86_64-linux-musl/libc.so
    [ -r "$real" ] || return 1
    echo "$real"
}

build_bench() {
    musl-gcc -O2 -pthread -Wall -o "$2" "$1/tools/speedcmp/speedbench.c"
}

drive_args() {
    local kind=$1 file=$2 extra=${3:-}
    case "$kind" in
        ide) DRIVE_ARGS=(-drive "file=$file,format=raw,if=ide,index=0$extra"); DRIVE_ROOT=/dev/sda ;;
        virtio) DRIVE_ARGS=(-drive "file=$file,format=raw,if=virtio$extra"); DRIVE_ROOT=/dev/vda ;;
        ahci) DRIVE_ARGS=(-device ich9-ahci,id=ahci0 -drive "file=$file,format=raw,if=none,id=hd0$extra" -device ide-hd,drive=hd0,bus=ahci0.0); DRIVE_ROOT=/dev/sda ;;
        nvme) DRIVE_ARGS=(-drive "file=$file,format=raw,if=none,id=hd0$extra" -device nvme,drive=hd0,serial=speedcmp); DRIVE_ROOT=/dev/nvme0n1 ;;
        *) echo "unknown drive kind: $kind" >&2; return 1 ;;
    esac
}

record_cpus() {
    local raw=$1 expected=$2 out=$3 got
    got=$(grep -ao 'C cpus [-0-9]*' "$raw" | head -1 | awk '{print $3}')
    printf '%s\n' "${got:-missing}" > "$out"
    if [ "${got:-missing}" != "$expected" ]; then
        echo "speedcmp: $raw reports cpus=${got:-missing}, expected $expected" >&2
        return 1
    fi
}

pick_pin_cpus() {
    local smp=${1:-$SPEED_SMP}
    if [ "${SPEED_PIN:-}" = "none" ] || ! command -v taskset >/dev/null 2>&1; then
        return 0
    fi
    if [ -n "${SPEED_PIN:-}" ]; then
        printf '%s\n' "$SPEED_PIN"
        return 0
    fi
    python3 tools/speedcmp/pickcpus.py "$smp" 2>/dev/null || true
}

build_osum_disk() {
    local root=$1 bench=$2 work=$3 disk=$4 libc spec p
    export FIRNLIB="$root/lib"
    . tools/lib/firnenv.sh
    firnenv_need_firnc1
    libc=$(resolve_musl_libc) || { echo "osum: no musl libc.so" >&2; return 1; }
    as --64 -o "$work/crt.o" kernel/user/crt.s || return 1
    spec="/lib/ /bin/ /tmp/ /etc/ /dev/ /proc/ /run/"
    for p in sh ls cat echo; do
        "$FIRNC1" "kernel/user/$p.fi" -o "$work/$p.o" > "$work/$p.log" 2>&1 || { head -5 "$work/$p.log" >&2; return 1; }
        ld -T kernel/user/user.ld --defsym=USER_ENTRY="_F1.u_start" -o "$work/$p.elf" "$work/crt.o" "$work/$p.o" 2>> "$work/$p.log" || return 1
        strip --strip-all "$work/$p.elf" 2>/dev/null
        spec="$spec /bin/$p=$work/$p.elf"
    done
    printf 'root:x:0:0:root:/root:/bin/sh\n' > "$work/passwd"
    if [ -n "${SPEED_ONLY:-}" ]; then
        printf '%s\n%s\n' "$SPEED_ONLY" "${SPEED_MIN_MS:-0}" > "$work/speedonly"
        spec="$spec /etc/speedonly=$work/speedonly"
    fi
    spec="$spec /lib/ld-musl-x86_64.so.1=$libc /bin/speedbench=$bench /etc/passwd=$work/passwd"
    bash tools/mkfsfi/mkfs.sh build "$disk" ${SPEED_DISK_BLOCKS:-393216} --v3 --inodes=${SPEED_INODES:-4096} ${SPEED_MKFS_OPTS-} $spec > "$work/mkfs.txt" 2>&1 || { tail -5 "$work/mkfs.txt" >&2; return 1; }
}

run_osum_boot() {
    local kernel=$1 disk=$2 words=$3 out=$4 idx=$5 work=$6 pin=${7:-}
    local live="$work/live-$idx.img" drive="${OSUM_DRIVE:-ahci}"
    local -a prefix=()
    [ -n "$pin" ] && command -v taskset >/dev/null 2>&1 && prefix=(taskset -c "$pin")
    cp "$disk" "$live"
    drive_args "$drive" "$live" "${SPEED_DRIVE_EXTRA-,snapshot=on}" || { rm -f "$live"; return 1; }
    "${prefix[@]}" timeout "$SPEED_BOOT_TIMEOUT" qemu-system-x86_64 "${SPEED_KVM[@]}" -smp "$SPEED_SMP" -m "$SPEED_MEM" -kernel "$kernel" \
        -append "osum vfs nokbd $(smp_boot_words "$SPEED_SMP" "$words") script=${SPEED_SCRIPT:-/bin/speedbench;exit}" \
        -serial "file:$out/osum-$idx.raw" -display none -no-reboot ${SPEED_MONITOR:+-monitor unix:$SPEED_MONITOR,server,nowait} \
        "${DRIVE_ARGS[@]}" -device isa-debug-exit,iobase=0xf4,iosize=0x04 > /dev/null 2>&1
    echo "osum run $idx rc=$?" >&2
    grep -a '^S ' "$out/osum-$idx.raw" | tr -d '\r' > "$out/osum-$idx.txt"
    rm -f "$live"
    record_cpus "$out/osum-$idx.raw" "$SPEED_SMP" "$out/osum-$idx.cpus"
}
