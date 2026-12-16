#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
TMPD=$(mktemp -d)
trap 'rm -rf "$TMPD"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
HEAVY=/root/jarvis/bin/heavy
STAGE="python3 -I tools/fonts/stage.py"
CATALOG=tools/fonts/catalog.json
export DESIGNBUILD="$TMPD/build"
export OSUM_RTC="base=2026-10-11T11:00:00,clock=vm"
PROGS="desktop taskbar settings launcher explorer netview taskmgr edit sh echo ls cat ps uname date df mkdir rm cp mv grep head tail wc find du chmod id whoami touch true false sleep kill sort uniq rmdir theme locate dhcp host ping netstat notify"
SCENE="$ROOT/tools/textlcd/scene.txt"

$STAGE $CATALOG assets/fonts "$TMPD/stage" > "$TMPD/stage.log" 2>&1 && ok "catalog stages: $(cat "$TMPD/stage.log")" || bad "catalog does not stage"

PKG="python3 -I tools/fonts/mkpkg.py"
$PKG build $CATALOG assets/fonts "$TMPD/pkgs" > "$TMPD/pkgs.log" 2>&1 && ok "signed packages build: $(wc -l < "$TMPD/pkgs.log") fonts" || bad "packages do not build"
for id in $(python3 -I -c 'import json,sys;print(" ".join(e["id"] for e in json.load(open(sys.argv[1]))))' $CATALOG); do
    $PKG check "$TMPD/pkgs/$id" > /dev/null 2>&1 || bad "package $id does not verify"
done
for want in ibm-plex-sans jetbrains-mono; do
    [ -f "$TMPD/pkgs/$want/font.inf.sig" ] && ok "package $want present and signed" || bad "package $want missing"
done
mkdir -p "$TMPD/pk1" "$TMPD/pk2" "$TMPD/pk3" "$TMPD/root"
cp -r "$TMPD/pkgs/inter/." "$TMPD/pk1/"; printf 'x' >> "$TMPD/pk1/regular.ttf"
$PKG check "$TMPD/pk1" > "$TMPD/pk1.log" 2>&1 && bad "package with changed font data accepted" || ok "changed font data rejected: $(cat "$TMPD/pk1.log")"
cp -r "$TMPD/pkgs/inter/." "$TMPD/pk2/"; sed -i 's/OFL-1.1/GPL-3.0/' "$TMPD/pk2/font.inf"
$PKG check "$TMPD/pk2" > "$TMPD/pk2.log" 2>&1 && bad "package with edited manifest accepted" || ok "edited manifest rejected: $(cat "$TMPD/pk2.log")"
cp -r "$TMPD/pkgs/inter/." "$TMPD/pk3/"; printf 'x' >> "$TMPD/pk3/font.inf.sig"
$PKG check "$TMPD/pk3" > "$TMPD/pk3.log" 2>&1 && bad "package with bad signature accepted" || ok "bad signature rejected: $(cat "$TMPD/pk3.log")"
$PKG install "$TMPD/pkgs/jetbrains-mono" "$TMPD/root" > /dev/null 2>&1 && grep -q "JetBrains Mono" "$TMPD/root/lib/fonts/index" && ok "install adds files and an index line" || bad "install did not add the font"

mkdir -p "$TMPD/m1" "$TMPD/m2" "$TMPD/m3"
cp -r assets/fonts/. "$TMPD/m1/"
printf 'x' >> "$TMPD/m1/inter/regular.ttf"
$STAGE $CATALOG "$TMPD/m1" "$TMPD/o1" > "$TMPD/m1.log" 2>&1 && bad "tampered font accepted" || ok "tampered font rejected: $(cat "$TMPD/m1.log")"
sed 's/"OFL-1.1"/"GPL-3.0"/' $CATALOG > "$TMPD/m2/catalog.json"
$STAGE "$TMPD/m2/catalog.json" assets/fonts "$TMPD/o2" > "$TMPD/m2.log" 2>&1 && bad "disallowed license accepted" || ok "disallowed license rejected: $(cat "$TMPD/m2.log")"
cp -r assets/fonts/. "$TMPD/m3/"; rm "$TMPD/m3/inter/LICENSE.txt"
$STAGE $CATALOG "$TMPD/m3" "$TMPD/o3" > "$TMPD/m3.log" 2>&1 && bad "font without license text accepted" || ok "font without license text rejected: $(cat "$TMPD/m3.log")"

mkdir -p "$TMPD/fuzz"
head -c 6000 /dev/urandom > "$TMPD/fuzz/regular.ttf"
printf '\x00\x01\x00\x00' | dd of="$TMPD/fuzz/regular.ttf" conv=notrunc 2>/dev/null
printf 'sans=/lib/fonts/inter/regular.ttf\nbold=/lib/fonts/inter/bold.ttf\nmono=/lib/fonts/noto-sans-mono/regular.ttf\n' > "$TMPD/good.conf"
printf 'sans=/lib/fonts/fuzz/regular.ttf\nmono=/lib/fonts/fuzz/regular.ttf\n' > "$TMPD/fuzz.conf"
printf 'sans=/etc/passwd\nmono=/lib/fonts/../../etc/passwd\n' > "$TMPD/evil.conf"

mkfs_extra() {
    local conf=$1 out="/lib/fonts/ /lib/fonts/fuzz/ /lib/fonts/index=$TMPD/stage/lib/fonts/index@0644 /lib/fonts/fuzz/regular.ttf=$TMPD/fuzz/regular.ttf@0644"
    local id
    for id in inter liberation-sans liberation-mono noto-sans-mono; do
        out="$out /lib/fonts/$id/ /lib/fonts/$id/regular.ttf=$TMPD/stage/lib/fonts/$id/regular.ttf@0644 /lib/fonts/$id/bold.ttf=$TMPD/stage/lib/fonts/$id/bold.ttf@0644"
    done
    [ -n "$conf" ] && out="$out /etc/fonts.conf=$conf@0644"
    [ -n "${3:-}" ] && out="$out /etc/fonts.alt=$3@0644"
    printf '%s' "$out"
}

$HEAVY bash tools/design/eh6.sh "$TMPD/o0" res=1280x800 accel=kvm nurbau=ja progs="$PROGS" > "$TMPD/build.log" 2>&1 \
    || { echo "build failed"; tail -5 "$TMPD/build.log"; exit 1; }

run_one() {
    EH_MKFS_EXTRA="$(mkfs_extra "$2" "" "${4:-}")" $HEAVY bash tools/design/eh6.sh "$TMPD/$1" res=1280x800 accel=kvm uiscale=1 tafel=nein progs="$PROGS" \
        drehbuch="${3:-$SCENE}" textsmooth=grey > "$TMPD/$1.log" 2>&1
}
printf 'sans=/lib/fonts/liberation-sans/regular.ttf\nbold=/lib/fonts/liberation-sans/bold.ttf\nmono=/lib/fonts/liberation-mono/regular.ttf\n' > "$TMPD/alt.conf"
: > "$TMPD/empty.conf"
run_one base "" &
p1=$!
run_one good "$TMPD/good.conf" &
p2=$!
run_one fuzz "$TMPD/fuzz.conf" &
p3=$!
run_one evil "$TMPD/evil.conf" &
p4=$!
run_one livecontrol "" tools/fonts/live.txt "$TMPD/empty.conf" &
p5=$!
run_one livechange "" tools/fonts/live.txt "$TMPD/alt.conf" &
p6=$!
wait $p1 $p2 $p3 $p4 $p5 $p6

[ -n "${FONTS_OUT:-}" ] && { mkdir -p "$FONTS_OUT"; for r in base good fuzz evil livecontrol livechange; do mkdir -p "$FONTS_OUT/$r"; cp "$TMPD/$r"/*.ppm "$TMPD/$r/serial.txt" "$TMPD/$r.log" "$FONTS_OUT/$r/" 2>/dev/null; done; cp "$TMPD/build.log" "$FONTS_OUT/"; }

count() { grep -ac "$2" "$TMPD/$1/serial.txt" 2>/dev/null || true; }
differ() { python3 -I tools/fonts/pixdiff.py "$TMPD/$1/01-startmenu.ppm" "$TMPD/$2/01-startmenu.ppm"; }

for r in base good fuzz evil; do
    [ -s "$TMPD/$r/01-startmenu.ppm" ] || { bad "$r: no picture"; continue; }
done
[ "$(count good 'custom font ok')" -ge 2 ] && ok "good config: custom fonts loaded ($(count good 'custom font ok') lines)" || bad "good config: no custom font line"
[ "$(count base 'custom font')" = 0 ] && ok "no config: default fonts, no custom line" || bad "no config printed a custom font line"
[ "$(count fuzz 'custom font reject')" -ge 1 ] && [ "$(count fuzz 'custom font ok')" = 0 ] && ok "fuzz font rejected ($(count fuzz 'custom font reject') lines)" || bad "fuzz font not rejected"
[ "$(count evil 'custom font')" = 0 ] && ok "paths outside /lib/fonts/ are ignored" || bad "path outside /lib/fonts/ was used"
dg=$(differ base good); df=$(differ base fuzz); de=$(differ base evil)
echo "differing pixels vs base: good=$dg fuzz=$df evil=$de"
[ "${dg:-0}" -ge "${FONTS_MIN_DIFF:-1000}" ] && ok "good config changes the picture ($dg pixels)" || bad "good config does not change the picture ($dg)"
[ "${df:-1}" -le "${FONTS_SAME_MAX:-500}" ] && ok "fuzz config falls back to the default picture ($df pixels)" || bad "fuzz config picture differs ($df)"
[ "${de:-1}" -le "${FONTS_SAME_MAX:-500}" ] && ok "evil config falls back to the default picture ($de pixels)" || bad "evil config picture differs ($de)"
[ -s "$TMPD/livecontrol/02-after.ppm" ] && [ -s "$TMPD/livechange/02-after.ppm" ] || bad "live scenes produced no picture"
dl=$(python3 -I tools/fonts/pixdiff.py "$TMPD/livecontrol/02-after.ppm" "$TMPD/livechange/02-after.ppm")
echo "live switch: differing pixels control vs change=$dl, custom font lines control=$(count livecontrol 'custom font ok') change=$(count livechange 'custom font ok')"
[ "$(count livecontrol 'custom font ok')" = 0 ] && ok "control: no custom font loaded" || bad "control loaded a custom font"
[ "$(count livechange 'custom font ok')" -ge 2 ] && ok "live change: running programs reloaded fonts ($(count livechange 'custom font ok') lines)" || bad "live change: no program reloaded its fonts"
[ "${dl:-0}" -ge "${FONTS_MIN_DIFF:-1000}" ] && ok "live change repaints the open start menu ($dl pixels)" || bad "live change does not change the picture ($dl)"
echo "FONTS: $pass passed, $fail failed"
[ "$fail" = 0 ]
