# SPDX-License-Identifier: GPL-2.0-only
# Loader-only cases: a tiny disk (ESP + fake kernel), a staged candidate, OVMF.

lu_esp() { # name installed candidate tries
    local img="$D/$1.img" off=$BE_PART_OFF
    be_orientos_esp "$img" "$2"
    printf 'timeout 0\nkeywait 0\nentry Gate\nkernel /EFI/osum/osum.mb\ncmdline loadergate\n' > "$D/$1.cfg"
    mcopy -o -i "$img@@$off" "$D/$1.cfg" ::osboot.cfg
    [ -n "${3:-}" ] && mcopy -i "$img@@$off" "$3" ::loader.nxt
    [ -n "${4:-}" ] && printf '%s\n' "$4" | mcopy -i "$img@@$off" - ::loader.try
    cp "$BE_VARS" "$D/$1.vars"
}

lu_tries() { mcopy -i "$D/$1.img@@$BE_PART_OFF" ::loader.try - 2>/dev/null | tr -d '\n'; }

# One boot; ends when the kernel is up, the machine resets (-no-reboot) or after <secs>.
lu_boot() { # name secs
    be_start "$D" "$1" "$D/$1.vars" nvme
    local i=0 pid
    pid=$(cat "$D/$1.pid" 2>/dev/null)
    while [ $i -lt $(($2 * 5)) ]; do
        grep -aq "FAKE KERNEL UP" "$D/$1.txt" 2>/dev/null && break
        [ -n "$pid" ] && ! kill -0 "$pid" 2>/dev/null && break
        sleep 0.2
        i=$((i + 1))
        [ -n "$pid" ] || pid=$(cat "$D/$1.pid" 2>/dev/null)
    done
    be_stop "$D" "$1"
    cp "$D/$1.txt" "$D/$1.last"
}

up() { grep -a "FAKE KERNEL UP" "$D/$1.last" | tail -1; }
says() { grep -aqF -- "$2" "$D/$1.last"; }

lu_chain_cases() {
    echo "== 2. loader only: the installed osboot tries the staged one =="
    lu_esp good "$D/installed.efi" "$D/next.efi" 0
    lu_boot good 60
    says good "osboot: trying new loader 1" && ok "good: candidate started" || bad "good: candidate not started"
    case "$(up good)" in *ldr=next*) ok "good: kernel booted through the candidate (ldr=next)" ;; *) bad "good: no ldr=next: $(up good)" ;; esac
    gleich "good: one start counted" "$(lu_tries good)" "1"

    lu_esp none "$D/installed.efi" "$D/next.efi"
    lu_boot none 60
    says none "trying new loader" && bad "unarmed candidate was started" || ok "no counter file: candidate (half written or not armed) ignored"
    case "$(up none)" in *ldr=next*) bad "unarmed: ldr=next" ;; *loadergate*) ok "unarmed: installed loader booted" ;; *) bad "unarmed: no kernel" ;; esac

    head -c 3000 "$D/next.efi" > "$D/cut.efi"
    local name
    for name in broken cut; do
        lu_esp "$name" "$D/installed.efi" "$D/$name.efi" 0
        lu_boot "$name" 60
        says "$name" "new loader failed, keeping the installed" && ok "$name candidate: reported" || bad "$name candidate: not reported"
        case "$(up "$name")" in *ldr=next*) bad "$name: ldr=next" ;; *loadergate*) ok "$name candidate: installed loader booted in the same start" ;; *) bad "$name: no kernel" ;; esac
        gleich "$name candidate: rejected" "$(lu_tries "$name")" "2"
    done

    lu_esp reset "$D/installed.efi" "$D/reset.efi" 0
    for name in 1 2; do
        lu_boot reset 60
        says reset "STUB LOADER RESETS" && ok "resetting candidate: start $name reached it" || bad "reset: start $name did not run it"
    done
    lu_boot reset 60
    says reset "STUB LOADER RESETS" && bad "reset: tried a third time" || ok "resetting candidate: not tried a third time"
    case "$(up reset)" in *loadergate*) ok "resetting candidate: installed loader booted on start 3" ;; *) bad "reset: no kernel on start 3" ;; esac

    lu_esp hang "$D/installed.efi" "$D/hang.efi" 0
    lu_boot hang 240
    says hang "STUB LOADER HANGS" && ok "hanging candidate started" || bad "hang: not started"
    lu_boot hang 240
    lu_boot hang 60
    case "$(up hang)" in *loadergate*) ok "hanging candidate: watchdog reset it twice, then the installed loader booted" ;; *) bad "hang: no kernel on start 3" ;; esac

    # Counter-proof: without the protocol in the installed loader the candidate is never looked at.
    lu_esp legacy "$D/legacy.efi" "$D/next.efi" 0
    lu_boot legacy 60
    says legacy "trying new loader" && bad "legacy loader started the candidate" || ok "counter-proof: the old osboot ignores a candidate"
}
