#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/sysext/run.sh -- the system-extension broker (/bin/sysextd) in a real guest, with counter-probes.
#
#   bash tools/sysext/run.sh
#
# Bundles: /apps/probe.prog and /apps/weak.prog run a shell, so everything they start is labelled app:probe / app:weak
# by the KERNEL. Ceilings (perm=) are set with `apprights ceil`. The person's answers use `sysext.answer` (no screen in
# this guest, so no dialog is shown; the dialog path is the window server's and is covered by tools/trustdlg).
# Checks: unlabelled caller refused; an app saying `--as user` is still itself; undeclared right refused with no
# question; grant question -> "no" keeps it out, "yes" lets it in; per-app limit; defaults wait for a confirm question;
# revoke (apprights set) drops the entry, uninstall (apprights forget) drops the rest; /etc/sysext.conf and the audit log.
set -uo pipefail
cd "$(dirname "$0")/../.."
export FIRNLIB="${FIRNLIB:-$(pwd)/lib}"
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
has() { grep -qaF -- "$2" "$1" && ok "$3" || bad "$3 -- '$2' missing"; }
hasnot() { grep -qaF -- "$2" "$1" && bad "$3 -- '$2' is there and should not be" || ok "$3"; }
part() { awk -v a="==$2==" -v b="==$3==" 'index($0,a){f=1;next} index($0,b){f=0} f' "$1"; }
TMPD=$(mktemp -d)
trap 'rm -rf "$TMPD"' EXIT
: "${OSUM_QEMU_ACCEL:=tcg}"
[ -e /dev/kvm ] && [ "$OSUM_QEMU_ACCEL" = tcg ] && OSUM_QEMU_ACCEL=kvm
. tools/lib/firnenv.sh
PROGS="sh cat echo sleep orientbus act sysextd apprights"
mkdir -p "$TMPD/bin"
bash tools/sync/build.sh "$TMPD/bin" 0 $PROGS > "$TMPD/b.txt" 2>&1 \
    && ok "programs build" || { bad "build"; head -20 "$TMPD/b.txt"; echo "SYSEXT: $pass passed, $fail failed"; exit 1; }
./tools/build-kernel.sh "$TMPD/k0.img" --stufe 0 > "$TMPD/k.txt" 2>&1 \
    && ok "kernel builds" || { bad "kernel"; tail -8 "$TMPD/k.txt"; echo "SYSEXT: $pass passed, $fail failed"; exit 1; }

# One script per caller; each line is a call whose answer is printed.
cat > "$TMPD/probe1.sh" <<'EOT'
echo ==P-ASK==
act call sysext.register point=autostart label=Probe
act call sysext.register point=autostart label=Probe
act call sysext.register point=hotkey
act call sysext.register point=nonsense
echo ==P-END==
EOT
cat > "$TMPD/weak1.sh" <<'EOT'
echo ==W-UNDECL==
act call sysext.register point=autostart
act call sysext.register point=autostart --as user
echo ==W-END==
EOT
cat > "$TMPD/probe2.sh" <<'EOT'
echo ==P-OK==
act call sysext.register point=autostart label=Probe
act call sysext.register point=autostart label=Probe
act call sysext.register point=tray label=Tray
act call sysext.register point=tray key=second label=Second
act call sysext.register point=shell.contextmenu key=.png label=Open-in-Probe
act call sysext.register point=defaults key=.png label=Probe
echo ==P-END2==
EOT
cat > "$TMPD/probe3.sh" <<'EOT'
echo ==P-UNREG==
act call sysext.unregister point=tray
act call sysext.unregister point=tray
act call sysext.unregister point=defaults key=.png --as user
echo ==P-END3==
EOT
cat > "$TMPD/s.sh" <<'EOT'
orientbus serve 60000 &
sleep -m 300
sysextd serve &
sleep 1
apprights ceil probe autostart tray shell.contextmenu defaults
apprights ceil weak tray
echo ==U-SPOOF==
act call sysext.register point=autostart
echo ==ROUND1==
/apps/probe.prog/start /t/probe1.sh
/apps/weak.prog/start /t/weak1.sh
echo ==U-PEND1==
act call sysext.pending
act call sysext.answer no=1 verdict=no
act call sysext.answer no=1 verdict=no
/apps/probe.prog/start /t/probe1.sh
act call sysext.pending
act call sysext.answer no=2 verdict=yes
sleep 1
act call sysext.register point=autostart
echo ==ROUND2==
/apps/probe.prog/start /t/probe2.sh
echo ==U-PEND2==
act call sysext.pending
act call sysext.answer no=3 verdict=yes
act call sysext.answer no=4 verdict=yes
act call sysext.answer no=5 verdict=yes
act call sysext.answer no=6 verdict=yes
sleep 1
/apps/probe.prog/start /t/probe2.sh
act call sysext.pending
act call sysext.answer no=7 verdict=yes
sleep 1
echo ==LIST1==
act call sysext.list
cat /etc/sysext.conf
cat /etc/handlers.conf
echo ==REVOKE==
apprights set probe tray defaults
act call sysext.list
echo ==UNREG==
/apps/probe.prog/start /t/probe3.sh
act call sysext.list
cat /etc/handlers.conf
echo ==FORGET==
apprights set probe tray autostart
apprights forget probe
act call sysext.list
cat /etc/sysext.conf
echo ==AUDIT==
cat /var/log/sysext.log
act stop
echo ==FERTIG==
EOT
printf 'ext .png /bin/pdfview\n' > "$TMPD/handlers.conf"
bash tools/mkfsfi/mkfs.sh build "$TMPD/d.img" 20000 /lib/ \
    "/lib/mono.ttf=assets/osum-mono.ttf" "/lib/sans.ttf=assets/osum-sans.ttf" \
    /bin/ /t/ /tmp/ /proc/ /dev/ /system/ /etc/ /etc/actions.d/ /etc/orientbus/ /var/ /var/log/ /apps/ /apps/probe.prog/ /apps/weak.prog/ \
    "/apps/probe.prog/start=$TMPD/bin/sh.elf" "/apps/weak.prog/start=$TMPD/bin/sh.elf" \
    "/etc/actions.d/sysext.actions=etc/actions.d/sysext.actions" "/etc/orientbus/policy=etc/orientbus/policy" "/etc/handlers.conf=$TMPD/handlers.conf" \
    $(for p in $PROGS; do echo "/bin/$p=$TMPD/bin/$p.elf"; done) \
    "/t/s.sh=$TMPD/s.sh" "/t/probe1.sh=$TMPD/probe1.sh" "/t/probe2.sh=$TMPD/probe2.sh" "/t/probe3.sh=$TMPD/probe3.sh" \
    "/t/weak1.sh=$TMPD/weak1.sh" > "$TMPD/mkfs.txt" 2>&1 || tail -3 "$TMPD/mkfs.txt"
timeout 240 qemu-system-x86_64 -accel "$OSUM_QEMU_ACCEL" -smp 1 -kernel "$TMPD/k0.img" -m 512 \
    -append "osum vfs nokbd bus script=sh /t/s.sh;exit" \
    -serial "file:$TMPD/o.raw" -display none -no-reboot \
    -drive "file=$TMPD/d.img,format=raw,if=ide,index=0" \
    -device isa-debug-exit,iobase=0xf4,iosize=0x04 >/dev/null 2>&1
tr -cd '\11\12\15\40-\176' < "$TMPD/o.raw" > "$TMPD/o.klar"
O="$TMPD/o.klar"
grep -qa '==FERTIG==' "$O" && ok "guest script ran to its end" || { bad "guest script did not finish"; tail -30 "$O" | sed 's/^/        /'; }
[ -n "${SYSEXT_SHOW:-}" ] && cat "$O"

part "$O" U-SPOOF ROUND1 > "$TMPD/p_spoof.txt"
has "$TMPD/p_spoof.txt" "not_an_app" "unlabelled caller (the person's shell) cannot register for an app"
part "$O" P-ASK P-END > "$TMPD/p_ask.txt"
has "$TMPD/p_ask.txt" "ask" "declared but not granted -> ask (grant question)"
has "$TMPD/p_ask.txt" "bad" "hotkey point and an unknown point are refused (no dead entry)"
part "$O" W-UNDECL W-END > "$TMPD/p_weak.txt"
[ "$(grep -ac 'undeclared' "$TMPD/p_weak.txt")" -ge 2 ] && ok "undeclared right refused, also with --as user (no question)" || bad "weak: expected 2x undeclared"
part "$O" U-PEND1 ROUND2 > "$TMPD/p_pend1.txt"
has "$TMPD/p_pend1.txt" "q=1|grant|probe|autostart|main" "pending list: ONE grant question for the repeated request (deduped)"
hasnot "$TMPD/p_pend1.txt" "q=1|grant|weak" "undeclared app never gets a question"
has "$TMPD/p_pend1.txt" "no_question" "answering a closed question is refused"
# the guest prints a call's answer after its audit line, so these two read the audit line
has "$O" "point=tray key=second result=limit" "per-app limit: second tray entry refused"
has "$O" "point=defaults key=.png result=pending" "defaults wait for the person's confirmation"
has "$O" "q=7|confirm|probe|defaults|.png" "the confirm question is a separate question after the grant"
part "$O" LIST1 REVOKE > "$TMPD/p_l1.txt"
has "$TMPD/p_l1.txt" "entry=autostart|probe|active|main|Probe" "autostart active after the grant"
has "$TMPD/p_l1.txt" "entry=defaults|probe|active|.png|Probe" "defaults active after the confirm"
has "$TMPD/p_l1.txt" "entry=shell.contextmenu|probe|active|.png|Open-in-Probe" "context-menu entry active"
has "$TMPD/p_l1.txt" "ext .png /apps/probe.osp/start # sysext" "confirmed default is written to /etc/handlers.conf (tagged)"
has "$TMPD/p_l1.txt" "ext .png /bin/pdfview" "the shipped handler line stays"
part "$O" REVOKE UNREG > "$TMPD/p_rev.txt"
hasnot "$TMPD/p_rev.txt" "entry=autostart|probe" "revoke: autostart entry gone with its right"
hasnot "$TMPD/p_rev.txt" "entry=shell.contextmenu|probe" "revoke: context-menu entry gone with its right"
has "$TMPD/p_rev.txt" "entry=tray|probe|active|main" "revoke: the entries of still-granted rights stay"
part "$O" UNREG FORGET > "$TMPD/p_unreg.txt"
hasnot "$TMPD/p_unreg.txt" "entry=tray|probe" "unregister removes the app's own entry"
hasnot "$TMPD/p_unreg.txt" "# sysext" "unregister takes the default out of /etc/handlers.conf again"
has "$TMPD/p_unreg.txt" "ext .png /bin/pdfview" "... and the shipped line is still there"
has "$TMPD/p_unreg.txt" "none" "second unregister: no such entry"
hasnot "$TMPD/p_unreg.txt" "entry=defaults|probe" "defaults entry was revoked earlier"
part "$O" FORGET AUDIT > "$TMPD/p_forget.txt"
has "$TMPD/p_forget.txt" "count=0" "uninstall (forget) drops every entry of the app"
part "$O" AUDIT FERTIG > "$TMPD/p_audit.txt"
has "$TMPD/p_audit.txt" "register" "audit log: register attempts"
has "$TMPD/p_audit.txt" "undeclared" "audit log: refused attempts too"
has "$TMPD/p_audit.txt" "grant" "audit log: grant decisions"
hasnot "$O" "panic" "no panic"
echo "SYSEXT: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
