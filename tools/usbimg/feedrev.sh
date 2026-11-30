#!/usr/bin/env bash
set -u
listing=${1:-}
url=${2:-}
parse() { sed -n 's/^fassung\t\([0-9][0-9]*\)\r\{0,1\}$/\1/p' | head -1; }
rev=""
[ -s "$listing" ] && rev=$(parse < "$listing")
if [ -z "$rev" ] && [ -n "$url" ]; then
    rev=$(curl -fsS -m 15 "$url/VERZEICHNIS" 2>/dev/null | parse)
fi
printf '%s' "$rev"
