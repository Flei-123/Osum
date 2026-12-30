#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/exptransfer/real_cases.sh -- sourced by run.sh: real Explorer copy/move/delete in a QEMU guest,
# verified against the guest disk image (mkfs list) after the run.
# Needs from the caller: ROOT, OUT, BUILD_SHARED, ok(), bad().

XFER_FILES="f1.bin f2.bin f3.bin f4.bin f5.bin f6.bin"

xfer_mkfs_extra() {
    local seed=$1 extra="/proc/ /xfersrc/ /xfersrc/pack/" f
    for f in $XFER_FILES; do
        extra="$extra /xfersrc/pack/$f=$seed@0644"
    done
    echo "$extra /xferdst/"
}

# xfer_guest <tree> <name> <script> <rebuild 0|1>; lang=en because the de layout types "/" as "-".
# The mkfs extra goes in via ";" and not "export VAR=.. bash cmd", which swallows the command.
xfer_guest() {
    local tree=$1 name=$2 script=$3 rebuild=$4
    ( cd "$tree" || exit 1
      export EH_MKFS_EXTRA; EH_MKFS_EXTRA=$(${XFER_EXTRA_FN:-xfer_mkfs_extra} "$OUT/seed.bin")
      [ "$rebuild" = 1 ] && export DESIGNREBUILD=1
      DESIGNBUILD="$BUILD_SHARED" bash tools/design/eh6.sh "$OUT/$name" \
          res=1920x1080 accel=kvm tafel=nein lang=en mode=light uiscale=1 \
          "extra=vfs nostart wigapp=/bin/explorer,/xfersrc" drehbuch="$script" ) > "$OUT/$name.log" 2>&1
}

xfer_disk_paths() {
    bash "$ROOT/tools/mkfsfi/mkfs.sh" list "$OUT/$1/disk.img" 2>/dev/null | awk '{print $1}'
}

# xfer_done_ok <case> <items>: the job ended without error and reported the expected item count.
xfer_done_ok() {
    local name=$1 items=$2
    if grep -aq "explorer: xfer done items=$items rc=0" "$OUT/$name/serial.txt" 2>/dev/null; then
        ok "$name: job finished (items=$items rc=0)"
    else
        bad "$name: expected 'explorer: xfer done items=$items rc=0'"
        grep -a "explorer: xfer\|explorer: confirm\|explorer: clip" "$OUT/$name/serial.txt" 2>/dev/null | tail -n 8
        tail -n 4 "$OUT/$name.log"
    fi
}

# xfer_disk_has <case> <path regex> <label> [count]
xfer_disk_has() {
    local name=$1 re=$2 label=$3 want=${4:-1} got
    got=$(xfer_disk_paths "$name" | grep -c -- "$re")
    if [ "$got" -ge "$want" ]; then ok "$name: $label"; else bad "$name: $label (found $got, want >= $want)"; fi
}

# xfer_disk_lacks <case> <path regex> <label>
xfer_disk_lacks() {
    local name=$1 re=$2 label=$3 got
    got=$(xfer_disk_paths "$name" | grep -c -- "$re")
    if [ "$got" = 0 ]; then ok "$name: $label"; else bad "$name: $label (still $got entries)"; fi
}

# Script prelude: open explorer on /xfersrc, select the first row (the "pack" folder).
xfer_script_select() {
    cat <<'EOF'
warteauf explorer: ready || 240
warte 4
klickauf ftabzeile0
warte 2
EOF
}

# Script prelude for copy or cut: put "pack" on the clipboard and jump to /xferdst (the paste comes after).
# The path field is pre-filled with "/xfersrc" (8 chars); Ctrl+L toggles and the field keeps focus
# after Enter, so Esc precedes Ctrl+V.
xfer_script_to_dst() {
    local clip_key=$1
    xfer_script_select
    cat <<EOF
marke explorer: clip n=
taste $clip_key
warteneu explorer: clip n=[0-9]+ || 40
taste ctrl-l
warte 2
taste backspace
taste backspace
taste backspace
taste backspace
taste backspace
taste backspace
taste backspace
taste backspace
tippe /xferdst
taste ret
warte 3
taste esc
warte 2
EOF
}

# Script for copy or cut: clipboard, jump to /xferdst, paste, wait for the job to finish.
xfer_script_paste() {
    xfer_script_to_dst "$1"
    cat <<EOF
marke explorer: xfer done
taste ctrl-v
warteneu explorer: xfer done || 60
warte 4
foto 01-after
EOF
}

# Script for delete: the confirm dialog falls back to the in-app dialog, Enter accepts it.
xfer_script_delete() {
    local del_key=$1
    xfer_script_select
    cat <<EOF
marke explorer: xfer done
taste $del_key
warte 4
taste ret
warteneu explorer: xfer done || 60
warte 4
foto 01-after
EOF
}

# xfer_run_cases <tree> <rebuild 0|1> <prefix>: guest runs + disk checks for the four operations.
# The prefix keeps the counter-probe runs apart from the real ones.
xfer_run_cases() {
    local tree=$1 rebuild=$2 pre=$3 name
    xfer_script_paste ctrl-c > "$OUT/dreh-copy.txt"
    xfer_script_paste ctrl-x > "$OUT/dreh-move.txt"
    xfer_script_delete delete > "$OUT/dreh-trash.txt"
    xfer_script_delete shift-delete > "$OUT/dreh-perm.txt"
    xfer_guest "$tree" "${pre}copy" "$OUT/dreh-copy.txt" "$rebuild"
    xfer_guest "$tree" "${pre}move" "$OUT/dreh-move.txt" 0
    xfer_guest "$tree" "${pre}trash" "$OUT/dreh-trash.txt" 0
    xfer_guest "$tree" "${pre}perm" "$OUT/dreh-perm.txt" 0
    name=${pre}copy
    xfer_done_ok "$name" 7
    xfer_disk_has "$name" '^/xferdst/pack/f[1-6]\.bin' "six files arrived" 6
    xfer_disk_has "$name" '^/xfersrc/pack/f[1-6]\.bin' "source is kept" 6
    name=${pre}move
    xfer_done_ok "$name" 1
    xfer_disk_has "$name" '^/xferdst/pack/f[1-6]\.bin' "six files arrived" 6
    xfer_disk_lacks "$name" '^/xfersrc/pack' "source is gone"
    name=${pre}trash
    xfer_done_ok "$name" 1
    xfer_disk_lacks "$name" '^/xfersrc/pack' "folder left its place"
    xfer_disk_has "$name" '^/users/tester/\.papierkorb/.*f[1-6]\.bin' "the six files sit in the recycle bin" 6
    name=${pre}perm
    xfer_done_ok "$name" 7
    xfer_disk_lacks "$name" '^/xfersrc/pack' "permanent delete: tree is gone"
    xfer_disk_lacks "$name" '^/users/tester/\.papierkorb' "permanent delete: nothing went to the recycle bin"
}

# xfer_mutate <file> <sed expr>: apply one mutation and fail loudly if it did not change the file,
# otherwise a stale sed pattern would turn the counter-proof into a false green.
xfer_mutate() {
    local file=$1 expr=$2 before
    before=$(cksum < "$file")
    sed -i "$expr" "$file"
    if [ "$before" = "$(cksum < "$file")" ]; then
        bad "counter-probe: mutation did not apply to $file ($expr)"
        return 1
    fi
}

# xfer_disk_present <case> <path regex>: 0 when the disk image lists a matching path.
xfer_disk_present() {
    # Not "list | grep -q": under pipefail grep's early exit kills the lister with SIGPIPE and the test turns false.
    local paths
    paths=$(xfer_disk_paths "$1")
    grep -q -- "$2" <<< "$paths"
}

# Counter-proofs on a mutant copy of the tree: the gate checks above must see the damage.
# Mutants: cut behaves as copy (source stays), trash reports success without moving, delete skips rmdir.
xfer_counter_probe() {
    local mt="$OUT/xmut" mbuild="$OUT/xmbuild"
    mkdir -p "$mt"
    tar -C "$ROOT" --exclude=.git -cf - . | tar -C "$mt" -xf -
    xfer_mutate "$mt/kernel/user/explorer/exptransfer.fi" 's/^        op = jobstate.OP_MOVE$/        op = jobstate.OP_COPY/' || return
    xfer_mutate "$mt/kernel/user/filejob.fi" 's/let tid: u64 = trash.hinein(rp)/let tid: u64 = 1/' || return
    xfer_mutate "$mt/kernel/user/filejob.fi" 's/let rc: u64 = io.remove_dir(dir_p)/let rc: u64 = 0/' || return
    xfer_script_paste ctrl-x > "$OUT/dreh-mmove.txt"
    xfer_script_delete delete > "$OUT/dreh-mtrash.txt"
    xfer_script_delete shift-delete > "$OUT/dreh-mperm.txt"
    BUILD_SHARED="$mbuild" xfer_guest "$mt" mut_move "$OUT/dreh-mmove.txt" 1
    BUILD_SHARED="$mbuild" xfer_guest "$mt" mut_trash "$OUT/dreh-mtrash.txt" 0
    BUILD_SHARED="$mbuild" xfer_guest "$mt" mut_perm "$OUT/dreh-mperm.txt" 0
    rm -rf "$mbuild" "$mt"
    if xfer_disk_present mut_move '^/xfersrc/pack/f1\.bin'; then
        ok "counter-probe: a move that leaves the source is caught"
    else
        bad "counter-probe: mutant move did not leave the source behind (gate would stay green)"
    fi
    if xfer_disk_present mut_trash '^/xfersrc/pack/f1\.bin'; then
        ok "counter-probe: a trash that leaves the folder in place is caught"
    else
        bad "counter-probe: mutant trash removed the folder anyway"
    fi
    if xfer_disk_present mut_perm '^/xfersrc/pack'; then
        ok "counter-probe: a permanent delete that leaves the folder is caught"
    else
        bad "counter-probe: mutant delete removed the folder anyway"
    fi
}
