# SPDX-License-Identifier: GPL-2.0-only
# Sourced by run.sh: opk-feed-live.sh must replace a split package together with its parts.
# Needs $WORK, $OPK, ok() and bad(). Signs with a throw-away key bundle.

SPLIT=splitdemo
SPLIT_FEED=$WORK/splitfeed

make_split() { # <dir> <version> <part content> ...
    local dir=$1 version=$2 n=0
    shift 2
    mkdir -p "$dir"
    : > "$dir/lx.manifest"
    for content in "$@"; do
        local part
        part=$(printf '%s.tar.part%03d' "$SPLIT" "$n")
        printf '%s' "$content" > "$dir/$part"
        printf 'part %03d %d %s\n' "$n" "$(stat -c %s "$dir/$part")" "$(sha256sum "$dir/$part" | cut -d' ' -f1)" >> "$dir/lx.manifest"
        n=$((n + 1))
    done
    printf 'name=%s\nversion=%s\ntitel=Split\ninfo=gate\nkeys=gate\nhandle=konsole\ndatei=lx.manifest %s\n' \
        "$SPLIT" "$version" "$dir/lx.manifest" > "$dir/recipe"
    python3 "$OPK" bauen "$dir/recipe" -o "$dir/$SPLIT-1.opk" > /dev/null
}

feed_publish() { # <dir with the package>
    FEED_ROOT=$SPLIT_FEED BUND=$WORK/bund.json OSUM_SIGN_PASS=gate BACKUP_ROOT=$WORK/backup \
        bash tools/store/opk-feed-live.sh "$1/$SPLIT-1.opk" > "$1/publish.log" 2>&1
}

parts_match() { # <dir with the package>: live parts are exactly the ones of this build
    local live=$SPLIT_FEED/aktuell
    [ "$(ls "$live" | grep -c "^$SPLIT\.tar\.part")" = "$(ls "$1" | grep -c "^$SPLIT\.tar\.part")" ] || return 1
    for part in "$1/$SPLIT".tar.part*; do cmp -s "$part" "$live/$(basename "$part")" || return 1; done
}

echo "== 4. split packages in the device feed =="
OSUM_SIGN_PASS=gate OSUM_ERSATZ_PASS=gate python3 tools/ota/keyring.py "$WORK/bund.json" anlegen > /dev/null
make_split "$WORK/split1" 1.0.0 first-a first-b first-c
make_split "$WORK/split2" 1.0.1 second-a second-b
make_split "$WORK/split3" 1.0.2 third-a
rm "$WORK/split3/$SPLIT.tar.part000"
# publish.py creates the set itself; only the first one has to bypass opk-feed-live.sh, which expects a live set.
if OSUM_SIGN_PASS=gate python3 tools/ota/publish.py "$SPLIT_FEED" --stand "$WORK/split1" --bund "$WORK/bund.json" > "$WORK/seed.log" 2>&1 \
    && parts_match "$WORK/split1"; then ok "seed feed holds the split package with 3 parts"; else bad "seed feed"; tail -5 "$WORK/seed.log"; fi
if feed_publish "$WORK/split2" && parts_match "$WORK/split2"; then
    ok "new version replaces the package and all its parts"
else
    bad "split package not replaced"; tail -5 "$WORK/split2/publish.log"
fi
if ! feed_publish "$WORK/split3" && parts_match "$WORK/split2"; then
    ok "counter-proof: a package with a missing part is refused, the live set stays"
else
    bad "counter-proof: incomplete package published"
fi
