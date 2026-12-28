#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/storeapps/run.sh -- every program that left the delivered image installs from its Store package,
# runs and is removed again, in a QEMU guest without the image bundle. Packages are built like a release
# (tools/store/bundlelib.sh) and served from a local signed source; no live store is touched.
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
export FIRNLIB="$ROOT/lib"
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
finish() { echo "STOREAPPS: $pass passed, $fail failed"; [ "$fail" = 0 ]; exit $?; }
WORK=$(mktemp -d); trap 'rm -rf "$WORK"' EXIT
OPK=${OPK:-$(python3 tools/lib/opkpfad.py)}
. tools/store/bundlelib.sh
ABI=$(bash tools/store/kernel-abi.sh)
GUEST_PROGS="sh ls cat echo opk ps open"
# start menu bundles of the programs the delivered image no longer carries
APPS=$(python3 -c 'import sys; sys.path.insert(0, "tools/pkginv"); import plan; print(*sorted(r.bundle for r in plan.load_plan().values() if plan.from_store_only(r)))')
[ -n "$APPS" ] || { bad "the plan names no Store-only program"; finish; }

mkdir -p "$WORK/bin" "$WORK/src"
bash tools/sync/build.sh "$WORK/bin" 0 $GUEST_PROGS > "$WORK/b.txt" 2>&1 && ok "guest programs build" || { bad "guest programs"; head -15 "$WORK/b.txt"; finish; }
./tools/build-kernel.sh "$WORK/k0.img" --stufe 0 > "$WORK/k.txt" 2>&1 && ok "kernel builds" || { bad "kernel build"; finish; }

files=()
for app in $APPS; do
    version=$(info_value "assets/apps/$app.osp/INFO" version)
    bundle_build "$app" "$WORK" && build_package "$app" "$version" "$(bundle_content_sha "$app" "$WORK")" \
        && ok "$app: package $version builds" || { bad "$app: package build"; finish; }
    cp "$WORK/$app-$version.opk" "$WORK/src/$app.opk"
done
python3 "$OPK" schluessel "$WORK/keys" > /dev/null 2>&1
python3 "$OPK" quelle "$WORK/src" --schluessel "$WORK/keys/geheim.key" > /dev/null 2>&1
# /bin/msgbox is stood in for by echo: its arguments show what the user would be asked (no surface here).
cat > "$WORK/s.sh" <<EOS
echo ==H-missing==
open /t/note.png
sleep 1
echo ==H-end==
EOS
for app in $APPS; do
    python3 tools/update/signpak.py "$WORK/keys/geheim.key" "$WORK/src/$app.opk" > /dev/null 2>&1
    files+=("/t/$app.opk=$WORK/src/$app.opk" "/t/$app.opk.sig=$WORK/src/$app.opk.sig")
    cat >> "$WORK/s.sh" <<EOS
echo ==I-$app==
opk install /t/$app.opk
opk trial ok
opk rebuild
ls /apps/$app.osp
echo ==S-$app==
/apps/$app.osp/start
echo ==R-$app==
opk remove $app
opk rebuild
ls /apps
echo ==E-$app==
EOS
done
cat >> "$WORK/s.sh" <<EOS
opk install /t/viewer.opk
opk trial ok
opk rebuild
echo ==H-installed==
open /t/note.png
sleep 1
echo ==H-done==
sleep 3
EOS
echo x > "$WORK/note.png"

bash tools/mkfsfi/mkfs.sh build "$WORK/g.img" 400000 --inodes=4096 /bin/ /t/ /system/ /apps/ /store/ /tmp/ /proc/ /dev/ /etc/ /var/ \
    $(for p in $GUEST_PROGS; do echo "/bin/$p=$WORK/bin/$p.elf"; done) \
    "/bin/msgbox=$WORK/bin/echo.elf" "/etc/handlers.conf=etc/handlers.conf" "/t/note.png=$WORK/note.png" \
    "/system/schluessel.pub=$WORK/src/oeffentlich.key" "${files[@]}" "/t/s.sh=$WORK/s.sh" \
    > "$WORK/mkfs.txt" 2>&1 || { bad "guest image"; tail -3 "$WORK/mkfs.txt"; finish; }
acc=tcg; [ -e /dev/kvm ] && acc=kvm
timeout 900 qemu-system-x86_64 -accel "$acc" -smp 1 -kernel "$WORK/k0.img" -m 1024 \
    -append "osum vfs nokbd script=sh /t/s.sh;exit" \
    -serial "file:$WORK/g.txt" -display none -no-reboot \
    -drive "file=$WORK/g.img,format=raw,if=ide,index=0" \
    -device isa-debug-exit,iobase=0xf4,iosize=0x04 > /dev/null 2>&1
tr -cd '\11\12\15\40-\176' < "$WORK/g.txt" > "$WORK/g.klar"
[ -n "${STOREAPPS_OUT:-}" ] && cp "$WORK/g.klar" "$STOREAPPS_OUT"

part() { awk -v a="==$1==" -v b="==$2==" '$0==a{f=1;next} $0==b{f=0} f' "$WORK/g.klar"; }
for app in $APPS; do
    part "I-$app" "S-$app" | grep -qF "opk: installed $app" && ok "$app: installs" || bad "$app: does not install"
    part "I-$app" "S-$app" | grep -qw start && ok "$app: bundle has its program" || bad "$app: no start file"
    started=$(part "S-$app" "R-$app")
    # a headless program ends with its own complaint ("no surface"); only the shell reports one that did not run
    echo "$started" | grep -aqF "cannot run /apps/$app.osp/start" && bad "$app: does not start" || ok "$app: program executes"
    part "R-$app" "E-$app" | grep -qw "$app.osp" && bad "$app: still there after remove" || ok "$app: removed again"
done
part H-missing H-end | grep -aqF -- "--get viewer" && ok "a file without its program offers the Store" || bad "no Store hint for a missing program"
part H-installed H-done | grep -aqF -- "--get" && bad "hint although the program is installed" || ok "installed program: no hint"
grep -aiqE 'panic|kernel fault|page fault|exception' "$WORK/g.klar" && bad "fault on the serial line" || ok "0 faults"
finish
