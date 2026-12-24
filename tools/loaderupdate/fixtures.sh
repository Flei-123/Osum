# SPDX-License-Identifier: GPL-2.0-only
# Loader builds for tools/loaderupdate/run.sh. All end up in $D:
#   installed.efi  this tree's osboot (knows the probation protocol)
#   next.efi       the same plus padding: a different, working, newer loader
#   legacy.efi     osboot of OLD_REF (no probation protocol)
#   broken.efi     not a program at all, reset.efi / hang.efi start and fail
# The broken ones carry the protocol marker so that `ota` stages them.

MARKER='#osboot-loader-trial-v1'

lu_stub() { # name
    as --64 -o "$D/$1.o" "tools/loaderupdate/$1.s" &&
        ld -m i386pep --subsystem 10 -e efi_main --image-base 0x10000000 -s -o "$D/$1.efi" "$D/$1.o" &&
        printf '%s\0' "$MARKER" >> "$D/$1.efi"
}

lu_old_tree() { # ref
    mkdir -p "$D/old" && git archive "$1" boot kernel lib | tar -x -C "$D/old"
}

lu_loaders() {
    bash tools/bootloader/build.sh "$D/installed.efi" > "$D/installed.log" 2>&1 || return 1
    { cat "$D/installed.efi"; head -c 4096 /dev/zero; } > "$D/next.efi"
    bash tools/bootloader/build-ref.sh "$OLD_REF" "$D/legacy.efi" > "$D/legacy.log" 2>&1 || return 1
    { printf '%s\0' "$MARKER"; head -c 65536 /dev/urandom; } > "$D/broken.efi"
    lu_stub reset && lu_stub hang
}
