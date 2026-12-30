osum_tmp_guard() {
    local given=$1 dir=$2
    [ -z "$given" ] || return 0
    [ -n "$dir" ] && [ -d "$dir" ] || return 0
    [ -z "${OSUM_KEEP_TMP:-}" ] || return 0
    OSUM_TMP_OWNED="${OSUM_TMP_OWNED:-} $dir"
    trap 'for d in $OSUM_TMP_OWNED; do rm -rf "$d"; done' EXIT
}

# link_tree SOURCE... TARGET: like cp -al, but real copies when TARGET is on another file system. The temp dir of a heavy run
# is a RAM disk, and hard links do not reach across.
link_tree() {
    local target=${*: -1} mode=-al
    [ -d "$target" ] || target=$(dirname -- "$target")
    [ "$(stat -c %d -- "$1")" = "$(stat -c %d -- "$target")" ] || mode=-a
    cp "$mode" "$@"
}
