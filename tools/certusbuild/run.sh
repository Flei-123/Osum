#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/certusbuild/run.sh -- the Certus browser is part of the stick: it builds, a broken build stops the image,
# and the booted stick loads a page in it.
#
#   /root/jarvis/bin/heavy bash tools/certusbuild/run.sh        STICK_IMG=<osum-usb.img> reuses a built stick
#                                                               CERTUSBUILD_KEEP=<dir> keeps screenshots and logs
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
. tools/lib/summary.sh
summary_begin CERTUSBUILD
. tools/lib/firnenv.sh
. tools/lib/stick-img.sh
. tools/stdapps/boot.sh
D=$(mktemp -d); SRVPID=""
cleanup() {
    [ -n "$SRVPID" ] && kill "$SRVPID" 2> /dev/null
    [ -n "${CERTUSBUILD_KEEP:-}" ] && { mkdir -p "$CERTUSBUILD_KEEP"; cp "$D"/vm/*.ppm "$D"/vm/serial.txt "$D"/*.log "$CERTUSBUILD_KEEP/" 2> /dev/null; }
    rm -rf "$D"; summary_guard
}
trap cleanup EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
finish() { summary_emit "$pass" "$fail" 8; exit; }
MIN_PAGE_PX=4000

echo "== 1. the compiler workaround is still needed =="
mkdir -p "$D/probe/lib" "$D/probe/app"
printf 'profile app\nexport { Area }\nstruct Area { x: i64 }\n' > "$D/probe/lib/area.fi"
printf 'profile app\nimport area\nexport { Area }\ntype Area = area.Area\n' > "$D/probe/lib/facade.fi"
printf 'profile app\nexport { Area }\ngc class Area { q: i64 }\n' > "$D/probe/app/track.fi"
printf 'profile app\nimport track\nimport facade\nfn main() -> i32 { let a: facade.Area = facade.Area { x: 0 }\n    return a.x as i32 }\n' > "$D/probe/app/main.fi"
if FIRNLIB="$D/probe/lib" "$FIRNC" "$D/probe/app/main.fi" -o "$D/probe/main" > "$D/probe.log" 2>&1; then
    bad "the pinned Firn keeps re-exported aliases now: delete kernel/user/certus/qualifyaliases.py and this check"
else
    grep -q "has no element 'Area'" "$D/probe.log" && ok "pinned Firn still loses a re-exported alias (qualifyaliases.py needed)" \
        || { bad "alias probe fails for another reason"; head -8 "$D/probe.log"; }
fi

echo "== 2. COUNTER-PROOF: a broken Certus stops the build =="
TREE=$(bash tools/certus/source.sh) || { bad "no Certus sources"; finish; }
cp -a "$TREE" "$D/broken"
echo 'this is not Firn' >> "$D/broken/lib/osum/certus_main.fi"
CERTUS_TREE="$D/broken" bash tools/certus/ensure.sh > "$D/broken.log" 2>&1 \
    && bad "ensure.sh reports success for a broken tree" || ok "ensure.sh fails for a broken tree"
if CERTUS_TREE="$D/broken" IMAGE_ID=certusbuild bash tools/usbimg/build.sh "$D/brokenstick" > "$D/brokenstick.log" 2>&1; then
    bad "the stick builds although Certus does not"
else
    grep -q 'the Certus browser does not build' "$D/brokenstick.log" && ok "the stick build aborts and names Certus" \
        || { bad "stick build failed for another reason"; tail -8 "$D/brokenstick.log"; }
fi
rm -rf "$D/brokenstick"

echo "== 3. Certus is in the stick =="
need_stick_img "$D" certusbuild || finish
rootimg=$(dirname "$STICK_IMG")/root.img
ELF=$(bash tools/certus/ensure.sh) || { bad "Certus does not build"; finish; }
bash tools/mkfsfi/mkfs.sh list "$rootimg" > "$D/list.log" 2>&1
grep -q "^/bin/certus $(stat -c%s "$ELF")\b" "$D/list.log" && ok "/bin/certus in the image is the built ELF ($(stat -c%s "$ELF") octets)" \
    || { bad "/bin/certus missing or not the built ELF"; grep certus "$D/list.log" | head -5; }
grep -q '^/apps/certus.osp/start ' "$D/list.log" && ok "Certus bundle in the image" || bad "/apps/certus.osp/start missing"
echo "   root image $(stat -c%s "$rootimg") octets"

echo "== 4. QEMU: the booted stick loads a page in Certus =="
mkdir -p "$D/www"
cat > "$D/www/p.htm" <<'HTML'
<!doctype html><html><head><title>Certus on the stick</title></head><body>
<h1>Served by the host</h1>
<div style="background:#0033aa;width:300px;height:80px"></div>
</body></html>
HTML
PORT=$(python3 -I -c "import socket;s=socket.socket();s.bind(('0.0.0.0',0));print(s.getsockname()[1]);s.close()")
( cd "$D/www" && exec python3 -I -m http.server "$PORT" --bind 0.0.0.0 > /dev/null 2> "$D/http.log" ) &
SRVPID=$!
printf 'taste meta_l\nwarte 5\ntippe certus\nwarte 3\ntaste ret\nwarte %s\nfoto certus-start\ntaste ctrl-l\nwarte 2\nlayout de\ntippe http://10.0.2.2:%s/p.htm\ntaste ret\nwarte %s\nfoto certus-page\n' \
    "$OPEN_WAIT_S" "$PORT" "$OPEN_WAIT_S" > "$D/open.txt"
stick_boot_and_drive "$STICK_IMG" "$D/vm" "$D/open.txt" > "$D/vm.log" 2>&1
blue() { python3 -I -c 'import sys; from PIL import Image
print(sum(1 for r,g,b in Image.open(sys.argv[1]).convert("RGB").getdata() if r<=12 and abs(g-51)<=12 and abs(b-170)<=12))' "$1" 2> /dev/null || echo 0; }
before=$(blue "$D/vm/certus-start.ppm"); after=$(blue "$D/vm/certus-page.ppm")
grep -q 'GET /p.htm' "$D/http.log" && ok "Certus fetched the page from the host" || bad "no GET /p.htm reached the host"
[ "$before" -lt 200 ] && ok "counter-proof: no page colour before the address was typed ($before px)" || bad "page colour already there before ($before px)"
[ "$after" -ge "$MIN_PAGE_PX" ] && ok "the page is rendered on screen ($after px)" || bad "page block missing on screen ($after px)"
finish
