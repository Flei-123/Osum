#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/kernel/buildcache.sh -- content-addressed cache for the two Firn compile steps of
# tools/build-kernel.sh (k.o from kmain.fi, uprog.o from uprog.fi).  ACCEL phase 1, B-01/B-02.
#
# WHY WHOLE-TREE KEYS: firnc compiles the whole kernel as ONE unit per root (kmain.fi / uprog.fi);
# there is no per-module object to cache.  So the key is the hash of EVERYTHING the compiler can
# read for that root, and a hit skips the compile completely (typically 40 s of the 44-58 s build):
#
#   key = sha256( firnc binary, the toolchain COMMIT, the prepared kernel copy (after brand/version
#                 substitution and stub swaps), lib/ (FIRNLIB), toolchain version, stage, root path,
#                 FORMAT )
#
# The commit hash and the image id are NOT part of the key: tools/build-kernel.sh compiles with fixed
# placeholders in kernel/lib/version.fi and tools/kernel/stampobj.py swaps in the real values after
# the compile (same byte size), so only real source changes miss -- across commits, branches and
# parallel workers sharing one cache dir.
#
# CORRECTNESS: the compile runs with cwd = the kernel copy and a RELATIVE root path, so no random
# mktemp name ends up in the object (before: 13312 occurrences of /tmp/tmp.XXXXXXXXXX in the image,
# two uncached builds differed in 133120 bytes).  `tools/kernel/buildcache-test.sh` proves
# cached == uncached == uncached again, byte for byte.
#
# Env: OSUM_BUILD_CACHE=off      disable (always compile)
#      OSUM_BUILD_CACHE=<dir>    cache directory (default /root/.osum-bcache, shared by ALL worker dirs)
#      OSUM_BUILD_CACHE_MAX_MB   prune least recently used entries above this size (default 8192)
#      OSUM_BUILD_CACHE_VERIFY=1 on a hit ALSO compile and compare (paranoid mode, costs the time)
# Log lines (stderr): "buildcache: hit|miss <root> key=<12 hex> (<n> ms)".

BC_FORMAT=1

bc_dir() {
    case "${OSUM_BUILD_CACHE:-}" in
        off) return 1 ;;
        "") printf '%s' "${OSUM_BCACHE_DIR:-/root/.osum-bcache}" ;;
        *) printf '%s' "$OSUM_BUILD_CACHE" ;;
    esac
}

# bc_tree_hash DIR [DIR...]   (paths relative to cwd; names + contents; deterministic)
bc_tree_hash() {
    find "$@" -type f -print0 2>/dev/null | LC_ALL=C sort -z | xargs -0 sha256sum 2>/dev/null | sha256sum | cut -c1-64
}

# bc_common_key FIRNC ROOT_DIR(kernel copy parent) STUFE [FLAGS...]
bc_common_key() {
    local firnc=$1 work=$2 stufe=$3
    shift 3
    {
        echo "format=$BC_FORMAT stufe=$stufe flags=$*"
        sha256sum "$firnc" | cut -d' ' -f1
        cat "${FIRN_TOOLCHAIN:-/nonexistent}/COMMIT" 2>/dev/null
        (cd "$work" && bc_tree_hash kernel)
        (cd "$ROOT" && bc_tree_hash lib)
        if [[ -n ${FIRNLIB:-} && $FIRNLIB != "$ROOT/lib" && -d $FIRNLIB ]]; then
            (cd "$FIRNLIB" && bc_tree_hash .)
        fi
    } | sha256sum | cut -c1-64
}

# bc_compile FIRNC WORK COMMONKEY ROOT_REL OUT [FLAGS...]   (the flags belong into COMMONKEY too)
#   compiles WORK/ROOT_REL into OUT with cwd=WORK (relative path), or copies the cached object.
bc_compile() {
    local firnc=$1 work=$2 ck=$3 rel=$4 out=$5 dir key t0 lock rc
    shift 5
    t0=$(date +%s%N)
    if ! dir=$(bc_dir) || [[ -z $ck ]] || ! mkdir -p "$dir/lock"; then
        (cd "$work" && "$firnc" "$@" -o "$out" "$rel"); return
    fi
    key=$(printf '%s %s' "$ck" "$rel" | sha256sum | cut -c1-64)
    if ! bc_kernel_hit "$dir/$key.o" "$out"; then
        # Gates of one tree start together: without the lock each of them compiled the same kernel (2 GB of RAM each).
        exec {lock}> "$dir/lock/$key"
        flock -w 900 "$lock"
        if ! bc_kernel_hit "$dir/$key.o" "$out"; then
            (cd "$work" && "$firnc" "$@" -o "$out" "$rel") && bc_kernel_store "$dir" "$key" "$out"
            rc=$?
            exec {lock}>&-
            [[ $rc -eq 0 ]] || return 1
            bc_kernel_say miss "$rel" "$key" "$t0"
            bc_prune "$dir"
            return 0
        fi
        exec {lock}>&-
    fi
    if [[ ${OSUM_BUILD_CACHE_VERIFY:-0} == 1 ]]; then
        (cd "$work" && "$firnc" "$@" -o "$out.verify" "$rel") || return 1
        cmp -s "$out" "$out.verify" || { echo "buildcache: VERIFY FAILED for $rel (cached object differs from fresh compile)" >&2; return 1; }
        rm -f "$out.verify"
    fi
    bc_kernel_say "hit " "$rel" "$key" "$t0"
}

bc_kernel_hit() { # OBJECT OUT
    [[ -f $1 ]] && cp -f "$1" "$2" 2>/dev/null && touch -c "$1"
}

# A full disk must not fail the build: OUT is there already, only the copy for the others is missing.
bc_kernel_store() { # DIR KEY OUT
    local tmp
    tmp=$(mktemp "$1/.put.XXXXXX") && cp -f "$3" "$tmp" && mv -f "$tmp" "$1/$2.o" && return 0
    rm -f "$tmp"
    echo "buildcache: could not store ${2:0:12}" >&2
}

bc_kernel_say() { # hit|miss ROOT_REL KEY START_NS
    echo "buildcache: $1 $2 key=${3:0:12} ($(( ($(date +%s%N) - $4) / 1000000 )) ms)" >&2
}

# bc_prune DIR: drop the least recently used objects above the size limit.  One pruner at a time and at most every ten
# minutes: the scan reads the whole cache directory.
bc_prune() {
    local dir=$1 max=${OSUM_BUILD_CACHE_MAX_MB:-8192} kb size file lock
    [[ -n $(find "$dir/.pruned" -mmin -10 2>/dev/null) ]] && return 0
    exec {lock}> "$dir/.prune.lock"
    if flock -n "$lock"; then
        touch "$dir/.pruned"
        kb=$(du -sk "$dir" 2>/dev/null | cut -f1)
        while [[ ${kb:-0} -gt $((max * 1024)) ]] && read -r size file; do
            rm -f "$file" "${file%.o}.log"
            kb=$((kb - size))
            [[ $kb -le $((max * 1024 * 8 / 10)) ]] && break
        done < <(find "$dir" -maxdepth 2 -name '*.o' -printf '%T@ %k %p\n' 2>/dev/null | sort -n | cut -d' ' -f2-)
        find "$dir/p" \( -name '*.deps' -o -name '*.log' \) -mtime +7 -delete 2>/dev/null
        find "$dir/lock" -type f -mtime +1 -delete 2>/dev/null
        find "$dir" -maxdepth 2 -name '.put.*' -mmin +60 -delete 2>/dev/null
    fi
    exec {lock}>&-
}

# ---------------------------------------------------------------------------------------------
# PROGRAM OBJECT CACHE (W-BUILD, 23.10.2026): one firnc -c step per program, keyed by what the
# compile really READ.  Two levels, like ccache's direct mode:
#   key1  = sha256(format, firnc, .gebaut, flags, source path, FIRNLIB, FIRN_* env, listing of all
#           .fi names under lib/ kernel/ and the toolchain lib  -- so a NEW file that shadows an import
#           changes the key)
#   deps  = p/<key1>.<listhash>.deps : the source files firnc read (--deps-out), ROOT-relative
#   obj   = p/<key1>.<listhash>.<contenthash>.o   (contenthash = sha256 of the content of all deps)
#   log   = p/<key1>.<listhash>.<contenthash>.log what the compiler printed; a hit prints it again
# A lookup tries every manifest of key1, hashes the listed files (~40 ms) and hits if the object exists.
# Unrelated edits elsewhere in kernel/ or lib/ therefore do NOT invalidate an unaffected program.
# Objects are bit-identical across worker dirs (checked: no absolute path in the object).
# WHO USES IT: every script that calls "$FIRNC" -c from tools/lib/firnenv.sh (through firnc-cached.sh),
# and the image builders (tools/usbimg/build.sh, tools/sync/build.sh) directly.  Proof: gate progcache.
# Concurrency: every write is a temp file in the same dir + mv -f (atomic); a failed cp falls back to compile;
# gates of one tree that need the same program at the same moment wait for ONE compile (lock/).
# Env: OSUM_BUILD_CACHE=off disables; OSUM_BUILD_CACHE_VERIFY=1 compiles on a hit too and compares.
# Log: "buildcache: phit|pmiss <src> key=<12 hex> (<ms> ms)" on stderr (not with BC_QUIET=1).

bc_list_hash() { # once per process: names of all .fi files (no contents)
    [[ -n ${BC_LIST_HASH:-} ]] && return 0
    BC_LIST_HASH=$( (cd "$ROOT" && find lib kernel "${FIRN_TOOLCHAIN:-/nonexistent}/lib" -type f -name '*.fi' 2>/dev/null | LC_ALL=C sort | sha256sum | cut -c1-64) )
    export BC_LIST_HASH
}

bc_rel() { local rp r; rp=$(cd "$ROOT" && pwd -P); r=${1//$ROOT/@}; printf '%s' "${r//$rp/@}"; }
bc_norm() { local rp; rp=$(cd "$ROOT" && pwd -P); sed -e "s|^$rp/||" -e "s|^$ROOT/||"; }

# $FIRNC of firnenv.sh is the caching wrapper itself; hashing or running it here would cache twice.
bc_real_firnc() { case $1 in */firnc-cached.sh) printf '%s' "${FIRNC_REAL:?FIRNC_REAL is not set}" ;; *) printf '%s' "$1" ;; esac; }

# bc_prepare FIRNC  (call once in the parent before forking jobs: list hash + compiler hash)
bc_prepare() { bc_list_hash; BC_FIRNC_PATH=$(bc_real_firnc "$1"); BC_FIRNC_SUM=$(sha256sum "$BC_FIRNC_PATH" | cut -c1-64); }

# bc_deps_hash DEPSFILE -> content hash of the files named in it (cwd = ROOT); non-zero when a file is gone
bc_deps_hash() {
    local sums
    sums=$(xargs -r -d '\n' -a "$1" sha256sum -- 2>/dev/null) && [[ -n $sums ]] || return 1
    printf '%s\n' "$sums" | sha256sum | cut -c1-64
}

# bc_deps_finish FILE: --deps-out list -> sorted ROOT-relative names, without the pseudo path of the collector inside firnc,
# plus the files pulled in by __include_str("...") (firnc does NOT list them; path is relative to the including file).
bc_deps_finish() {
    local file inc
    bc_norm < "$1" | grep -vx 'lib/gc/gc.fi' > "$1.n"
    {
        cat "$1.n"
        xargs -r -d '\n' -a "$1.n" grep -aoH '__include_str("[^"]*")' -- 2>/dev/null |
            sed 's/^\(.*\):__include_str("\(.*\)")$/\1\t\2/' |
            while IFS=$'\t' read -r file inc; do realpath -m "$(dirname "$file")/$inc"; done | bc_norm
    } | LC_ALL=C sort -u > "$1"
    rm -f "$1.n"
    [[ -s $1 ]]
}

# bc_deps_untouched DEPSFILE STAMP: no listed file changed since STAMP.  WHY: an edit DURING the compile would store the
# object of the old text under the hash of the new one, for every worker dir on this machine.
bc_deps_untouched() {
    [[ -z $(xargs -r -d '\n' -a "$1" sh -c 'find "$@" -maxdepth 0 -cnewer "$0" -print' "$2" 2>&1) ]]
}

bc_prog_key() { # SRC FLAGS...  (needs BC_FIRNC_SUM and BC_LIST_HASH)
    {
        echo "pformat=2 $BC_FIRNC_SUM $BC_LIST_HASH $1 $(bc_rel "${FIRNLIB:-}")"
        cat "${BC_GEBAUT:-${FIRN_TOOLCHAIN:-/nonexistent}/COMMIT}" 2>/dev/null
        shift
        printf '%s\n' "$@"
        env | grep '^FIRN_' | LC_ALL=C sort
    } | sha256sum | cut -c1-64
}

bc_prog_say() { # phit|pmiss SRC KEY1 START_NS
    local ms=$(( ($(date +%s%N) - $4) / 1000000 ))
    [[ -n ${BC_QUIET:-} ]] || printf 'buildcache: %-5s %s key=%s (%s ms)\n' "$1" "$2" "${3:0:12}" "$ms" >&2
    [[ -z ${BC_STATS:-} ]] || echo "$1 $2 $ms" >> "$BC_STATS"
}

bc_prog_hit() { # DIR KEY1 OUT: copy the stored object of these exact sources, print its compiler log again
    local dir=$1 key1=$2 out=$3 manifest hash base
    for manifest in $(ls -t "$dir/p/$key1".*.deps 2>/dev/null | head -8); do
        hash=$(bc_deps_hash "$manifest") || continue
        base=${manifest%.deps}.$hash
        [[ -f $base.o ]] && cp -f "$base.o" "$out" 2>/dev/null || continue
        touch -c "$base.o" "$base.log" "$manifest" 2>/dev/null
        [[ -f $base.log ]] && cat "$base.log" >&2
        return 0
    done
    return 1
}

bc_prog_store() { # DIR KEY1 OUT TMP: file TMP.deps / TMP.log and the fresh object OUT under their content hash
    local dir=$1 key1=$2 out=$3 tmp=$4 hash base
    bc_deps_finish "$tmp.deps" && bc_deps_untouched "$tmp.deps" "$tmp" && hash=$(bc_deps_hash "$tmp.deps") || return 1
    base=$dir/p/$key1.$(sha256sum < "$tmp.deps" | cut -c1-64)
    cp -f "$out" "$tmp.o" || return 1
    if [[ -s $tmp.log ]]; then mv -f "$tmp.log" "$base.$hash.log"; fi
    mv -f "$tmp.o" "$base.$hash.o" && mv -f "$tmp.deps" "$base.deps"
}

bc_prog_compile() { # DIR KEY1 OUT SRC FIRNC FLAGS...
    local dir=$1 key1=$2 out=$3 src=$4 firnc=$5 tmp rc
    shift 5
    tmp=$(mktemp "$dir/.put.XXXXXX") || { "$firnc" "$@" -c "$src" -o "$out"; return; }
    "$firnc" "$@" --deps-out="$tmp.deps" -c "$src" -o "$out" 2> "$tmp.log"
    rc=$?
    cat "$tmp.log" >&2
    [[ $rc -eq 0 ]] && bc_prog_store "$dir" "$key1" "$out" "$tmp"
    rm -f "$tmp" "$tmp".*
    return $rc
}

# bc_cc OUT SRC FIRNC [FLAGS...]    (cwd = ROOT, FIRNLIB as the caller set it)
#   runs: FIRNC FLAGS -c SRC -o OUT, cached.  Compiler output goes to stderr/stdout of the caller.
bc_cc() {
    local out=$1 src=$2 firnc dir key1 t0 lock rc
    firnc=$(bc_real_firnc "$3")
    shift 3
    t0=$(date +%s%N)
    if ! dir=$(bc_dir) || [[ ${OSUM_PROG_CACHE:-1} = 0 ]] || ! mkdir -p "$dir/p" "$dir/lock" 2>/dev/null; then
        "$firnc" "$@" -c "$src" -o "$out"; return
    fi
    bc_list_hash
    [[ -n ${BC_FIRNC_SUM:-} && ${BC_FIRNC_PATH:-} == "$firnc" ]] || { BC_FIRNC_SUM=$(sha256sum "$firnc" | cut -c1-64); BC_FIRNC_PATH=$firnc; }
    key1=$(bc_prog_key "$src" "$@")
    if ! bc_prog_hit "$dir" "$key1" "$out"; then
        exec {lock}> "$dir/lock/$(printf '%s %s' "$key1" "$(pwd -P)" | sha256sum | cut -c1-32)"
        flock -w 900 "$lock"
        if ! bc_prog_hit "$dir" "$key1" "$out"; then
            bc_prog_compile "$dir" "$key1" "$out" "$src" "$firnc" "$@"
            rc=$?
            exec {lock}>&-
            [[ $rc -eq 0 ]] || return $rc
            bc_prog_say pmiss "$src" "$key1" "$t0"
            bc_prune "$dir"
            return 0
        fi
        exec {lock}>&-
    fi
    if [[ ${OSUM_BUILD_CACHE_VERIFY:-0} == 1 ]]; then
        "$firnc" "$@" -c "$src" -o "$out.verify" || return 1
        cmp -s "$out" "$out.verify" || { echo "buildcache: VERIFY FAILED for $src" >&2; return 1; }
        rm -f "$out.verify"
    fi
    bc_prog_say phit "$src" "$key1" "$t0"
}

# bc_jobs  -> number of parallel compile jobs (OSUM_BUILD_JOBS, default 6; ONE heavy slot, never nested heavy)
bc_jobs() { local j=${OSUM_BUILD_JOBS:-6}; [[ $j =~ ^[0-9]+$ && $j -ge 1 ]] || j=1; echo "$j"; }
