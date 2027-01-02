#!/usr/bin/env bash

. "$(dirname "${BASH_SOURCE[0]}")/jobs.sh"

# up_profile <wurzeldatei> -> druckt "app" oder "kernel"
up_profile() {
    if grep -qa '^profile app' "$1" 2>/dev/null; then
        printf 'app\n'
    else
        printf 'kernel\n'
    fi
}

# up_build <cc> <prog> <obj> <elf> <crt> <uld> <stufe> [err]
up_build() {
    local cc="$1" prog="$2" obj="$3" elf="$4" crt="$5" uld="$6" stufe="$7"
    local err="${8:-$3.err}"
    local src="kernel/user/$prog.fi"
    local prof="" usecrt="$crt"

    [ -f "$src" ] || { echo "up_build: $src missing" > "$err"; return 1; }

    if [ "$(up_profile "$src")" = app ]; then
        prof="--profile=app"
        usecrt=""
    fi

    # shellcheck disable=SC2086
    "$cc" $prof -c "$src" -o "$obj" > "$err" 2>&1 || return 1
    ld -T "$uld" --defsym=USER_ENTRY="_F$stufe.u_start" \
        -o "$elf" $usecrt "$obj" >> "$err" 2>&1 || return 1
    strip --strip-all "$elf" 2>/dev/null
    return 0
}

# ----------------------------------------------------------------------
# All programs of a test bed

# up_is_current <elf> <newest source> -> 0 when the program does not have to be built again.  A program is not only its own
# file (every one imports the widget library), so the newest source of kernel/ and lib/ decides for all of them.
up_is_current() {
    [ -s "$1" ] && [ -n "$2" ] && [ "$1" -nt "$2" ]
}

# up_build_bed_program <builddir> <program>: compiler log in e-<program>; on failure the report is in failed-<program>
up_build_bed_program() {
    local dir=$1 program=$2 crt="$1/crt.o" entry="--defsym=USER_ENTRY=_F0.u_start" profile=""
    local source="kernel/user/$2.fi"
    [ "$(up_profile "$source")" = app ] && { profile=--profile=app; crt=""; }
    # EH_APP_PROGS="fvviewer": ring 3 app profile, linked like pakete/bauen.sh (no crt, no USER_ENTRY)
    case " ${EH_APP_PROGS:-} " in *" $program "*) profile=--profile=app; crt=""; entry="" ;; esac
    # shellcheck disable=SC2086
    if ! "$FIRNC" $profile ${OPTL:-} $(prog_opt "$program") -c "$source" -o "$dir/$program.o" > "$dir/e-$program" 2>&1; then
        { echo "FAILED compiling $program"; head -30 "$dir/e-$program"; } > "$dir/failed-$program"
    elif ! ld ${GCS:-} -T kernel/user/user.ld $entry -o "$dir/$program.elf" $crt "$dir/$program.o" 2> "$dir/ld-$program"; then
        { echo "FAILED linking $program"; cat "$dir/ld-$program"; } > "$dir/failed-$program"
    else
        strip --strip-all "$dir/$program.elf"
    fi
}

# up_build_bed <builddir> <rebuild: empty = only what is out of date> <program>...
#   The one way a test bed gets its kernel/user programs: several at once (OSUM_BUILD_JOBS, default 6) and through the
#   shared object cache behind $FIRNC.  OPTL / GCS as tools/sync/gc.sh sets them.  Prints the first failure, returns 1.
up_build_bed() {
    local dir=$1 rebuild=$2 newest program pids=() jobs=${OSUM_BUILD_JOBS:-6}
    shift 2
    if [ ! -s "$dir/crt.o" ] || [ -n "$rebuild" ]; then
        as --64 -o "$dir/crt.o" kernel/user/crt.s || { echo "FAILED: crt.s"; return 1; }
    fi
    newest=$(bash tools/design/newest-source.sh)
    for program in "$@"; do
        rm -f "$dir/failed-$program"
        [ -z "$rebuild" ] && up_is_current "$dir/$program.elf" "$newest" && continue
        job_slot "$jobs"
        up_build_bed_program "$dir" "$program" &
        pids+=($!)
    done
    [ ${#pids[@]} -eq 0 ] || wait "${pids[@]}"
    for program in "$@"; do
        [ -f "$dir/failed-$program" ] && { cat "$dir/failed-$program"; return 1; }
    done
    return 0
}
