#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok() { echo "  OK    $*"; pass=$((pass+1)); }
bad() { echo "  FAIL  $*"; fail=$((fail+1)); }

PROCESS_ALIASES="xfx freeviewer-host runbox snipt vaultui"
ROLES="python3 -I tools/appsmenu/roles.py"

# 1. every manifest source names a role, the sources agree, the Store tables follow them
out=$($ROLES check .) && ok "every INFO / apps.tab row names a role; Store tables agree" || { bad "role inventory"; echo "$out"; }

# 2. the inventory is a conscious decision: the table lists every package with its reason
$ROLES list . > "$T/actual.tsv"
cut -f1,2 tools/appsmenu/roles.tsv | grep -v '^#' | sort > "$T/expected.tsv"
sort "$T/actual.tsv" | diff - "$T/expected.tsv" > "$T/inv.diff" && ok "inventory equals tools/appsmenu/roles.tsv ($(wc -l < "$T/actual.tsv") packages)" || { bad "inventory differs from roles.tsv"; cat "$T/inv.diff"; }

# 3. user-visible rules the boss asked for
role_of() { awk -F'\t' -v n="$1" '$1 == n {print $2}' "$T/actual.tsv"; }
[ "$(role_of lock)" = system ] && ok "lock screen is a system component" || bad "lock screen role"
[ "$(role_of zip)" = handler ] && ok "archive tool is a file handler" || bad "archive role"
for n in linuxrt mesa-virgl runtime-glibc-debian13 themetest; do
    [ "$(role_of $n)" = runtime ] && ok "$n is a runtime / test fixture" || bad "$n must be role runtime"
done

# 4. the generated package INFO carries the role (this is where hidden used to get lost)
while IFS='|' read -r pkg _rest; do
    case "$pkg" in ""|\#*) continue ;; esac
    python3 -I tools/loader/mkinfo.py tools/loader/apps.tab "$pkg" > "$T/info" 2> "$T/info.err" \
        && grep -qx "role=$(role_of "$pkg")" "$T/info" || { bad "generated INFO of $pkg lacks role=$(role_of "$pkg")"; cat "$T/info.err"; }
done < tools/loader/apps.tab
grep -q 'menu=' tools/loader/pakete.sh && bad "pakete.sh writes the old menu= key" || ok "pakete.sh has no second INFO writer (mkinfo.py only)"

# 5. the one reader: appdir lists role=app only, in the grid and in the search
grep -q 'fn listed(' kernel/user/appdir.fi && grep -q 'if listed(i) && matches(i, term)' kernel/user/appdir.fi \
    && ok "appdir.search filters through listed()" || bad "appdir.search does not filter through listed()"
grep -q 'f_menu\|hidden_of\|A_HIDE' kernel/user/appdir.fi && bad "appdir still has the old menu=hidden path" || ok "appdir has no menu=hidden path"

python3 -I tools/appreg/build.py "$ROOT" "$T/reg" > "$T/reg.log" 2>&1 && ok "registry builds" || { bad "registry build"; cat "$T/reg.log"; }
for a in $PROCESS_ALIASES; do
    d="$T/reg/usr/share/appreg/$a"
    [ -s "$d/symbol" ] && [ -s "$d/title" ] && ok "process $a resolves to a symbol and a title ($(head -1 "$d/title"))" || bad "process $a has no symbol or title"
done
[ "$(head -1 "$T/reg/usr/share/appreg/xfx/title")" = Firefox ] && ok "xfx is shown as Firefox" || bad "xfx title"
[ "$(head -1 "$T/reg/usr/share/appreg/freeviewer-host/title")" = "Remote control" ] && ok "freeviewer-host is shown as Remote control" || bad "freeviewer-host title"

mkdir -p "$T/c"; cp -a tools assets pakete "$T/c/"; sed -i '/^xfx\t/d' "$T/c/tools/appreg/alias.tsv"
python3 -I tools/appreg/build.py "$T/c" "$T/creg" > /dev/null 2>&1
[ ! -e "$T/creg/usr/share/appreg/xfx" ] && ok "counter-proof: without the alias row xfx has no registry entry" || bad "counter-proof: xfx entry exists without alias row"
# counter-proofs on a copy of the tree: each break must turn the inventory red
mutant() { # <label> <file> <sed expression>
    rm -rf "$T/m"; mkdir -p "$T/m"; cp -a tools assets pakete lib kernel "$T/m/" 2>/dev/null
    sed -i "$3" "$T/m/$2"
    python3 -I "$T/m/tools/appsmenu/roles.py" check "$T/m" > "$T/m.out" && bad "counter-proof: $1 not caught" || ok "counter-proof: $1 is caught"
}
mutant "INFO without role" assets/apps/calc.osp/INFO '/^role=/d'
mutant "old menu=hidden key back" assets/apps/run.osp/INFO 's/^role=system/menu=hidden/'
mutant "apps.tab row without role" tools/loader/apps.tab 's/^zip|\(.*\)|handler$/zip|\1/'
mutant "unknown role word" tools/loader/apps.tab 's/|handler$/|archive/'
mutant "handler not hidden in Store tables" lib/store/sysclass.fi 's/\\nzip\\n/\\n/'
rm -rf "$T/m"; mkdir -p "$T/m/tools/loader"; cp tools/loader/mkinfo.py "$T/m/tools/loader/"; sed '/^zip|/s/|handler$//' tools/loader/apps.tab > "$T/m/apps.tab"
python3 -I "$T/m/tools/loader/mkinfo.py" "$T/m/apps.tab" zip > /dev/null 2>&1 && bad "counter-proof: mkinfo builds a package without role" || ok "counter-proof: mkinfo refuses a package without role"
echo "APPSMENU: $pass ok, $fail fail"
[ "$fail" -eq 0 ]
