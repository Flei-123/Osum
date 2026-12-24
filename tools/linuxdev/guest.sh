# SPDX-License-Identifier: GPL-2.0-only
# Guest side of tools/linuxdev/run.sh (busybox ash of the Alpine root). One "DEV <name> PASS|FAIL <detail>" line per check.
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
ROUNDS=${ROUNDS:-5}
TRACE=/tmp/dev-check.log
# tcc, not gcc: Alpine links cc1 non-PIE at 0x400000 and the loader cannot place an image that large there.
export CC=tcc

check() { # check <name> <command...>
    name=$1
    shift
    if timeout 240 "$@" > $TRACE 2>&1; then
        echo "DEV $name PASS"
    else
        echo "DEV $name FAIL rc=$? $(tail -n 4 $TRACE | tr '\n' ' ' | cut -c1-300)"
    fi
}

mount -t proc proc /proc 2>/dev/null
mkdir -p /dev/shm /tmp/dev && chmod 1777 /dev/shm /tmp
echo "DEV-START cpus=$(nproc)"

# --- python multiprocessing, musl (Alpine) and glibc (the host's interpreter) --------------------------------------
for method in fork spawn forkserver; do
    check mp_musl_$method python3 /opt/dev/mp_check.py $method
    [ -x /opt/glibc/python3 ] && check mp_glibc_$method /opt/glibc/python3 /opt/dev/mp_check.py $method
done

# --- long command lines through real tools -------------------------------------------------------------------------
mkdir -p /tmp/dev/long && cd /tmp/dev/long
i=0
while [ $i -lt 3000 ]; do
    echo x > "a_source_file_with_a_reasonably_long_name_number_$i.txt"
    i=$((i + 1))
done
check long_expansion sh -c 'n=$(ls -d $(ls) | wc -l); [ $n -eq 3000 ] || { echo count=$n; false; }'
echo 'int main(void){ return V2999 - 2999; }' > m.c
defs=$(i=0; while [ $i -lt 3000 ]; do printf -- ' -DV%s=%s' $i $i; i=$((i + 1)); done)
check long_compiler sh -c "$CC $defs m.c -o m && ./m"

# --- make -j4 on every processor, jobserver over a pipe and over a fifo ---------------------------------------------
mkdir -p /tmp/dev/make && cd /tmp/dev/make
i=0
while [ $i -lt 12 ]; do
    echo "int f$i(void) { return $i; }" > f$i.c
    i=$((i + 1))
done
echo 'int main(void) { return 0; }' > main.c
{
    echo 'OBJS := $(patsubst %.c,%.o,$(wildcard *.c))'
    echo 'app: $(OBJS)'
    printf '\t$(CC) -o $@ $(OBJS)\n'
    echo '%.o: %.c'
    printf '\t$(CC) -c $< -o $@ && true\n'
} > Makefile
mkdir -p /tmp/dev/tree && cd /tmp/dev/tree
{
    echo 'SUBS := s1 s2 s3 s4 s5 s6'
    echo 'all: $(SUBS)'
    echo '$(SUBS):'
    printf '\t+$(MAKE) -f leaf.mk TAG=$@\n'
    echo '.PHONY: all $(SUBS)'
} > Makefile
{
    echo 'JOBS := $(shell seq 1 40)'
    echo 'all: $(addprefix j,$(JOBS))'
    echo 'j%:'
    printf '\t@: > $(TAG).$@ ; true\n'
} > leaf.mk
for style in pipe fifo; do
    check make_compile_$style sh -c "cd /tmp/dev/make && r=0; while [ \$r -lt $ROUNDS ]; do rm -f *.o app; make -j4 --jobserver-style=$style && ./app || exit 1; r=\$((r + 1)); done"
    check make_recursive_$style sh -c "cd /tmp/dev/tree && r=0; while [ \$r -lt $ROUNDS ]; do rm -f s?.j*; make -j4 --jobserver-style=$style && [ \$(ls s?.j* | wc -l) -eq 240 ] || exit 1; r=\$((r + 1)); done"
done

# --- cmake + ninja --------------------------------------------------------------------------------------------------
if command -v cmake > /dev/null && command -v ninja > /dev/null; then
    mkdir -p /tmp/dev/cm && cp /tmp/dev/make/*.c /tmp/dev/cm/ && cd /tmp/dev/cm
    printf 'cmake_minimum_required(VERSION 3.20)\nproject(dev C)\nfile(GLOB SRC *.c)\nadd_executable(app ${SRC})\n' > CMakeLists.txt
    check cmake_ninja sh -c 'cd /tmp/dev/cm && cmake -G Ninja -B build . && ninja -C build -j4 && build/app'
fi
echo "FX-END"
