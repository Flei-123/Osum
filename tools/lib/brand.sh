# SPDX-License-Identifier: GPL-2.0-only

brand_load() {
    local root="${1:-.}"
    local conf="$root/editions/standard.conf"
    if [ ! -f "$conf" ]; then
        echo "brand.sh: $conf is missing" >&2
        return 1
    fi
    local k v line
    while IFS= read -r line; do
        case "$line" in
            ''|'#'*) continue ;;
            *=*) ;;
            *) continue ;;
        esac
        k=${line%%=*}
        v=${line#*=}
        k=$(printf '%s' "$k" | tr -d ' \t')
        v=${v%\"}; v=${v#\"}
        v=${v%\'}; v=${v#\'}
        case "$k" in
            product|kernel|vendor|slug|web|feed)
                k=$(printf '%s' "$k" | tr '[:lower:]' '[:upper:]')
                eval "BRAND_$k=\$v" ;;
        esac
    done < "$conf"

    local f e
    for f in PRODUCT KERNEL VENDOR SLUG WEB FEED; do
        eval "e=\${OSUM_BRAND_$f:-}"
        [ -n "$e" ] && eval "BRAND_$f=\$e"
        eval "v=\${BRAND_$f:-}"
        if [ -z "$v" ]; then
            echo "brand.sh: field $f is missing in $conf" >&2
            return 1
        fi
    done

    BRAND_FILE=$(printf '%s' "$BRAND_PRODUCT" \
        | tr '[:upper:]' '[:lower:]' \
        | tr -cd 'a-z0-9-')
    if [ -z "$BRAND_FILE" ]; then
        echo "brand.sh: no file name can be derived from product='$BRAND_PRODUCT'" >&2
        return 1
    fi
    BRAND_ROOT=$(cd "$root" && pwd)
    export BRAND_PRODUCT BRAND_KERNEL BRAND_VENDOR BRAND_SLUG \
           BRAND_WEB BRAND_FEED BRAND_FILE BRAND_ROOT
}

brand_render() {
    python3 "$BRAND_ROOT/tools/brand/brandrender.py" "$BRAND_ROOT/editions/standard.conf" "$1" "$2"
}
