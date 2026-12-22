#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate `stdenv`: the guest finds commands through PATH like on Linux, every process hands its own environment
# on, `#!/usr/bin/env` scripts start, and the old fixed "/bin/" prefix turns the gate red.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/qemu.sh
. tools/lib/firnenv.sh
export FIRNLIB="$(pwd)/lib"

PROGS="sh env cat echo grep wc head which xargs su sleep"
BLOCKS=16384
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
pass=0
fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }

# Files that may spell out "/bin/": they name files to install or recognise, they do not look commands up.
BIN_PREFIX_ALLOWED="bench.fi ctlrun.fi ctlswap.fi ota/otaapps.fi ota/otajoin.fi ota/apply/oafiles.fi ota/apply/oastore.fi opk/opkarch.fi ulib.fi"

ratchet() {
    local file new=""
    for file in $(grep -rlaE '"/bin/\\0' kernel/user --include=*.fi | sed 's|^kernel/user/||' | sort); do
        case " $BIN_PREFIX_ALLOWED " in *" $file "*) ;; *) new="$new $file" ;; esac
    done
    [ -z "$new" ] && ok "ratchet: no command starter prefixes /bin/ by hand" || bad "ratchet: new /bin/ prefix in$new (use cmdsearch)"
    ! grep -rqaE 'SYS_SETENV|SYS_OSUM_SETENV' kernel lib && ok "ratchet: no global environment syscall" || bad "ratchet: SETENV is back"
}

echo "== 1. host: ratchets =="
ratchet
command -v qemu-system-x86_64 > /dev/null 2>&1 || { echo "STDENV: skipped, qemu-system-x86_64 is not available"; exit 0; }

build_progs() {
    bash tools/sync/build.sh "$T/bin" 0 $PROGS > "$T/progs.log" 2>&1
}

echo "== 2. build =="
mkdir -p "$T/bin"
bash tools/build-kernel.sh "$T/k0.img" --stufe 0 > "$T/kernel.log" 2>&1 && ok "kernel builds" || { bad "kernel build"; tail -5 "$T/kernel.log"; exit 1; }
build_progs && ok "programs build" || { bad "program build"; tail -5 "$T/progs.log"; exit 1; }

printf 'root:x:0:0:root:/:/bin/sh\ntester:x:1000:1000:Tester:/users/tester:/bin/sh\n' > "$T/passwd"
printf 'root:x:0:\ntester:x:1000:\n' > "$T/group"
printf '#!/bin/sh\necho tool-from-opt $1\n' > "$T/mytool"
printf '#!/usr/bin/env sh\necho env-shebang $1\n' > "$T/envtool"
printf 'export FROM_PROFILE=yes\nPATH=$HOME/pbin:$PATH\n' > "$T/profile"
printf 'echo profile=$FROM_PROFILE\nptool\nexit\n' > "$T/stdin.sh"
printf '#!/bin/sh\necho ptool-ran\n' > "$T/ptool"
cat > "$T/args.sh" <<'SCRIPT'
for a in "$@"; do echo "[$a]"; done
echo n=$#
SCRIPT

LONG=abcdefghijklmnopqrstuvwxyz0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ
{
    echo 'echo ==BEGIN=='
    echo 'echo path=$PATH'
    echo 'echo home=$HOME'
    echo 'export PATH=/opt/bin:$PATH'
    echo 'mytool one'
    echo 'envtool two'
    echo 'env mytool via-execve'
    echo 'env envtool via-execve'
    echo 'which mytool cat'
    echo 'echo cat | xargs which'
    echo 'FOO=bar env | grep FOO='
    echo 'echo after=$FOO'
    echo 'export INHERITED=yes'
    echo "sh -c 'sh -c \"env\"' | grep INHERITED="
    echo "export LONG=$LONG$LONG$LONG$LONG"
    echo "sh -c 'echo \$LONG' | wc -c"
    for i in $(seq 1 40); do echo "export VAR_NUMBER_$i=$i"; done
    echo "sh -c 'env' | grep VAR_NUMBER_ | wc -l"
    echo 'unset INHERITED'
    echo 'echo gone=$INHERITED'
    echo 'nosuchcommand'
    echo 'echo status=$?'
    echo 'sh /t/args.sh a "b c" d'
    echo 'su tester env | grep HOME='
    echo 'su tester env | grep PATH=/users'
    echo 'su tester sh < /t/stdin.sh | grep -v ready'
    echo 'echo ==END=='
} > "$T/main.sh"

cat > "$T/want" <<WANT
path=/.local/bin:/usr/local/bin:/usr/bin:/bin
home=/
tool-from-opt one
env-shebang two
tool-from-opt via-execve
env-shebang via-execve
/opt/bin/mytool
/bin/cat
/bin/cat
FOO=bar
after=
INHERITED=yes
249
40
gone=
status=127
[a]
[b c]
[d]
n=3
HOME=/users/tester
PATH=/users/tester/.local/bin:/usr/local/bin:/usr/bin:/bin
profile=yes
ptool-ran
WANT

image() {
    local spec="/bin/" p
    for p in $PROGS; do spec="$spec /bin/$p=$T/bin/$p.elf"; done
    bash tools/mkfsfi/mkfs.sh build "$1" $BLOCKS --v3 $spec /etc/ /etc/passwd="$T/passwd" /etc/group="$T/group" \
        /usr/ /usr/bin/ /usr/bin/env@/bin/env /opt/ /opt/bin/ /opt/bin/mytool="$T/mytool"@755 /opt/bin/envtool="$T/envtool"@755 \
        /users/ /users/tester/ /users/tester/.profile="$T/profile" /users/tester/pbin/ /users/tester/pbin/ptool="$T/ptool"@755 \
        /t/ /t/main.sh="$T/main.sh" /t/args.sh="$T/args.sh" /t/stdin.sh="$T/stdin.sh" > "$T/mkfs.log" 2>&1
}

run_guest() {
    timeout 180 $QEMU_X86 -kernel "$T/k0.img" -m 256 -append "osum vfs nokbd nosched noproc nofs script=sh /t/main.sh;exit" \
        -serial "file:$1" -display none -no-reboot -drive "file=$T/disk.img,format=raw,if=ide,index=0" \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 > /dev/null 2>&1
}

transcript() {
    awk '/^==BEGIN==$/ {f=1; next} /^==END==$/ {f=0} f' "$1" | tr -d '\r' \
        | grep -vE '^(elf: |key: |osum: |user fault: |acpiev: |thermal: |execas: |osum\$ |sh: (bye|ready|cannot run))'
}

echo "== 3. guest =="
image "$T/disk.img" && ok "image built" || { bad "mkfs"; tail -5 "$T/mkfs.log"; exit 1; }
run_guest "$T/ser.txt"
transcript "$T/ser.txt" > "$T/got"
if diff -u "$T/want" "$T/got" > "$T/diff"; then
    ok "PATH search, inheritance, long and many variables, shebang, su and ~/.profile behave as on Linux"
else
    bad "transcript differs"
    sed 's/^/        /' "$T/diff" | head -40
fi

echo "== 4. counter-proof: the old lookup (/bin/ only) =="
cp -r kernel/user "$T/old-user"
python3 -I - "$T/old-user/cmdsearch.fi" <<'PY' && ok "mutant applied" || bad "mutant does not apply"
import sys
path = sys.argv[1]
text = open(path).read()
anchor, result = "static mut tried:", "        list = stdenv.system_path()\n    }\n    return list\n"
if anchor not in text or result not in text:
    sys.exit(1)
text = text.replace(anchor, 'static mut OLD_BIN: [u8; 5] = "/bin\\0"\n' + anchor, 1)
text = text.replace(result, "        list = stdenv.system_path()\n    }\n    return (&OLD_BIN[0 as usize]) as u64\n", 1)
open(path, "w").write(text)
PY
"$FIRNC" -c "$T/old-user/sh.fi" -o "$T/old.o" > "$T/old.log" 2>&1 \
    && ld -T kernel/user/user.ld --defsym=USER_ENTRY="_F0.u_start" -o "$T/bin/sh.elf" "$T/bin/crt.o" "$T/old.o" >> "$T/old.log" 2>&1 \
    && ok "old shell builds" || { bad "old shell build"; head -5 "$T/old.log"; }
image "$T/disk.img" && run_guest "$T/old.txt"
transcript "$T/old.txt" > "$T/old.got"
if grep -q '^==BEGIN==' "$T/old.txt" && ! diff -q "$T/want" "$T/old.got" > /dev/null && ! grep -q '^tool-from-opt one' "$T/old.got"; then
    ok "counter-proof: with the /bin/ prefix the PATH commands are not found"
else
    bad "counter-proof: the old lookup stays green or did not run"
fi

echo "STDENV: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
