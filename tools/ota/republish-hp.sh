#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/ota/republish-hp.sh ["<notes>"] [--dry]
#   One command: fetch origin/main, build the HP image of it, select every /bin program that differs from the
#   baseline the HP was installed with (HP_BASE, default first line of tools/ota/device-bases.txt), publish kernel + overlay to the dev feed
#   (tools/ota/publish-hp.sh) and clean up. Afterwards the HP only needs `/bin/ota system apply restart`.
#   Env: HP_BASE=<image dir(s) of the installed baselines, space separated: a file ships when it differs from ANY of them>  HP_REF=<git ref, default origin/main>
#        HP_ONLY="a b c" limits the overlay to the listed programs (small first step for a slow bridge)
#        HP_NO_EXTRAS=1 drops the absolute-path files (a device with an old ota refuses them: first step only /bin)
#        HP_SAME_KERNEL=1 publishes the kernel of HP_BASE (what the HP runs): the HP applies the overlay live, no trial boot
#        HP_DEVBIN=<stones dir> adds the single-file dev tools (curl git make tcc + git https helpers) as absolute-path overlay files
#        HP_FX_PACK=<dir from tools/linuxapps/hppack.py> adds usr/share/xfx/{firefox.tar.partNNN (gz <= 3.9 MB each, from HP_FX_PACK/parts or packsplit.py),firefox.manifest,user.js} to the overlay (HP_ONLY must then list wayd tar xfx);
#                   the HP needs a root of >= 1 GiB (HP_STICK=1 images since ba9f4ee5), the apply refuses cleanly below 2x the size
#        HP_LX_PARTS=<dir with NAME.tar.partNNN> adds the Linux app parts as usr/share/lx/ overlay files (each gz <= 3.9 MB, checked)
#        HP_DEV=1 ships assets/jarvis/permissions-hp-dev.conf (devmode = yes, screenshot = always, input = yes) as /etc/jarvis/permissions.conf;
#                 without it the HP gets permissions-hp.conf back = dev mode OFF (see docs/DEVMODE.md)
#        HP_SKIP_EXTRAS="/etc/x /usr/share/y/*" removes these staged absolute-path files again (device keeps its own, e.g. personal /etc/jarvis/permissions.conf)
#        HP_KEEP_IMAGE=1 keeps the built image dir.  Run directly (not via heavy) when the heavy queue hangs.
set -euo pipefail
REPO=${OSUM_MAIN_CHECKOUT:-/root/jarvis/projects/u_DiS4in7esMF1/osum}
HP_BASE=${HP_BASE:-$(head -1 "$(dirname "$0")/device-bases.txt")}
HP_REF=${HP_REF:-origin/main}
ABB=${JARVIS_ABB:-/root/abbilder}
[ -s "$ABB/hp-device.key" ] || export JARVIS_DEVICE_KEY=${JARVIS_DEVICE_KEY:-$ABB/vm-device.key}
NOTES=${1:-"HP update from $HP_REF"}
DRY=""
for a in "$@"; do [ "$a" = "--dry" ] && DRY=--dry; done
[ "$NOTES" = "--dry" ] && NOTES="HP update from $HP_REF"
read -r -a BASES <<< "$HP_BASE"
for base in "${BASES[@]}"; do
    [ -d "$base" ] || { echo "republish-hp: baseline $base missing"; exit 1; }
done
PRIMARY_BASE=${BASES[0]}
differs_from_any_base() {
    local rel=$1 candidate=$2 base
    for base in "${BASES[@]}"; do
        if [ ! -f "$base/$rel" ] || ! cmp -s "$base/$rel" "$candidate"; then return 0; fi
    done
    return 1
}
cd "$REPO"
. tools/lib/firnenv.sh
git fetch -q origin
WT=$(mktemp -d /root/jarvis/data/staff_wt/orientos/republish.XXXXXX)
IMG=/root/abbilder/hp-feed-$$
cleanup() {
    git -C "$REPO" worktree remove --force "$WT" > /dev/null 2>&1 || rm -rf "$WT"
    git -C "$REPO" worktree prune
    [ -n "${HP_KEEP_IMAGE:-}" ] || rm -rf "$IMG"
}
trap cleanup EXIT
rm -rf "$WT"
git worktree add -q --detach "$WT" "$HP_REF"
firnenv_prepare_old_tree "$WT"
cd "$WT"
# The toolchain exported above is the one the (stale) main checkout pins; a tree with its own firnenv.sh must build
# with its own pin, so build.sh must not inherit FIRNC/FIRNC1 (old pin 0.1.5027 lacks rt.buf_take).
if [ -f tools/lib/firnenv.sh ]; then unset FIRNC FIRNC1; fi
COUNT=$(git rev-list --count HEAD)
echo "republish-hp: $(git rev-parse --short HEAD) count $COUNT"
[ -n "${HP_DEV:-}" ] && export JARVIS_CONF=assets/jarvis/permissions-hp-dev.conf && echo "republish-hp: DEV MODE config shipped"
IMAGE_ID=hp-feed HP_STICK=1 bash tools/usbimg/build.sh "$IMG" > "$IMG.log" 2>&1 || { tail -20 "$IMG.log"; exit 1; }
PROGS=()
EXTRA=$(mktemp -d)
LINKS=$(mktemp)
trap 'cleanup; rm -rf "$EXTRA" "$LINKS"' EXIT
for f in "$IMG"/*.elf; do
    n=$(basename "$f" .elf)
    [ "$n" = "osum.mb" ] && continue
    [ -s "$f" ] || continue
    grep -qx "$n" tools/ota/sysapp-managed.txt && continue
    if [ -n "${HP_ONLY:-}" ]; then case " $HP_ONLY " in *" $n "*) ;; *) continue ;; esac; fi
    if differs_from_any_base "$n.elf" "$f"; then PROGS+=("$n"); fi
done
while read -r dest rel; do
    [ -s "$IMG/$rel" ] || continue
    if differs_from_any_base "$rel" "$IMG/$rel"; then
        mkdir -p "$EXTRA/$(dirname "${dest#/}")"
        cp "$IMG/$rel" "$EXTRA/${dest#/}"
        echo "republish-hp: extra $dest"
    fi
done < <([ -n "${HP_NO_EXTRAS:-}" ] || cat tools/ota/overlay-extras.txt)
[ -n "${HP_NO_EXTRAS:-}" ] || bash tools/ota/stage-extras.sh "$IMG" "$EXTRA"
[ -n "${HP_NO_EXTRAS:-}" ] || bash tools/ota/stage-shim.sh "$EXTRA"
[ -n "${HP_NO_EXTRAS:-}" ] || bash tools/ota/stage-firmware.sh "$EXTRA"
if [ -n "${HP_FX_PACK:-}" ]; then
    export BUNDLE_INCLUDE_STORE_APPS=1
    mkdir -p "$EXTRA/usr/share/xfx"
    if [ -f "$HP_FX_PACK/parts/firefox.tar.part000" ]; then
        cp "$HP_FX_PACK"/parts/firefox.tar.part* "$EXTRA/usr/share/xfx/"
    else
        python3 -I tools/linuxapps/packsplit.py "$HP_FX_PACK/firefox.tar" "$EXTRA/usr/share/xfx" > /dev/null
    fi
    cp "$HP_FX_PACK/firefox.manifest" assets/xfx/user.js assets/xfx/userChrome.css "$EXTRA/usr/share/xfx/"
    echo "republish-hp: firefox pack $(stat -c%s "$HP_FX_PACK/firefox.tar") octets in $(ls "$EXTRA/usr/share/xfx" | grep -c '\.part') parts"
fi
if [ -n "${HP_LX_PARTS:-}" ]; then
    mkdir -p "$EXTRA/usr/share/lx"
    for part in "$HP_LX_PARTS"/*.tar.part*; do
        [ "$(gzip -9 -c "$part" | wc -c)" -le 3900000 ] || { echo "republish-hp: $part gz over 3.9 MB"; exit 1; }
        cp "$part" "$EXTRA/usr/share/lx/"
    done
    echo "republish-hp: linux app parts $(ls "$EXTRA/usr/share/lx" | wc -l)"
fi
if [ -n "${HP_DEVBIN:-}" ]; then
    for pair in curl:/bin/curl git:/bin/git make:/bin/make tcc:/bin/tcc gitexec/git-remote-http:/libexec/git-core/git-remote-http gitexec/git-http-fetch:/libexec/git-core/git-http-fetch; do
        [ -s "$HP_DEVBIN/${pair%%:*}" ] || continue
        mkdir -p "$EXTRA/$(dirname "${pair#*:}" | cut -c2-)"
        cp "$HP_DEVBIN/${pair%%:*}" "$EXTRA${pair#*:}"
        echo "republish-hp: devbin ${pair#*:}"
    done
fi
for skip in ${HP_SKIP_EXTRAS:-}; do
    rm -rf "$EXTRA"$skip
done
ALLPROGS=()
for f in "$IMG"/*.elf; do n=$(basename "$f" .elf); [ "$n" = "osum.mb" ] || ALLPROGS+=("$n"); done
python3 tools/k15/bundle.py assets/apps "$EXTRA.bundle" nur="${ALLPROGS[*]} term" > "$EXTRA.blist"
python3 -I tools/ota/bundlefiles.py "$EXTRA.blist" "$EXTRA"
python3 tools/k15/bundle.py assets/apps "$EXTRA.bundle" nur="${PROGS[*]} term" \
    | sed -n 's|^\(/apps/[A-Za-z0-9._-]*/start\)@\(/bin/[A-Za-z0-9._-]*\)$|\1 \2|p' \
    | grep -v '^/apps/terminal.osp/start ' > "$LINKS" || true
echo "/apps/terminal.osp/start /bin/term" >> "$LINKS"
rm -rf "$EXTRA.bundle" "$EXTRA.blist"
echo "republish-hp: ${#PROGS[@]} overlay programs, $(wc -l < "$LINKS") app links"
[ -n "${HP_SAME_KERNEL:-}" ] && export FEED_KERNEL="$PRIMARY_BASE/osum.mb"
OVL_EXTRA_DIR="$EXTRA" OVL_LINKS="$LINKS" bash tools/ota/publish-hp.sh "$IMG" "$NOTES" "${PROGS[@]}" $DRY
rm -f "$IMG.log"
