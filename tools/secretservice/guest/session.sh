# Guest side of tools/secretservice/qemu.sh. Runs in the native sh: a busybox shell is a Linux program, and everything
# it starts would carry its label. Markers start with "SS"; the host types into the vault prompt after "SS ask".
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
busybox mkdir -p /run /var/log /tmp/ss /home/tester
busybox chmod 1777 /tmp
busybox chown -R 1000:1000 /home/tester /tmp/ss
setsess 1000
vaultd /secrets &
sleep 2
export DBUS_SESSION_BUS_ADDRESS=unix:path=/run/xfx-1000/bus

echo SS ask create
lxapp secdemo start
busybox sh /t/wait.sh /var/log/lx-secdemo.log 'SECDEMO done' 240
busybox grep -hE '^(SECDEMO|xdg|lx|secretd|portald)' /var/log/lx-secdemo.log > /tmp/ss/first.txt
busybox sed 's/^/SS log /' /tmp/ss/first.txt
busybox sh /t/check.sh electron-backend /tmp/ss/first.txt has 'backend=gnome_libsecret available=true'
busybox sh /t/check.sh electron-key-in-vault /tmp/ss/first.txt has 'encrypted version=v11'

echo SS phase tool
su tester /usr/bin/secret-tool store --label=Chat app chat account anna < /t/a1.txt
su tester /usr/bin/secret-tool lookup app chat > /tmp/ss/lookup.txt
busybox sh /t/check.sh lookup-own /tmp/ss/lookup.txt same /t/a1.txt
su tester /usr/bin/secret-tool store --label=Chat app chat account anna < /t/a2.txt
su tester /usr/bin/secret-tool lookup app chat account anna > /tmp/ss/lookup.txt
busybox sh /t/check.sh replace-own /tmp/ss/lookup.txt same /t/a2.txt
su tester /usr/bin/secret-tool search --all app chat > /tmp/ss/search.txt 2>&1
busybox sh /t/check.sh search-own /tmp/ss/search.txt has 'attribute.account = anna'
# secret-tool prints only the last part of the item's path.
busybox sed -n 's|^\[/*\(.*\)\]$|/org/freedesktop/secrets/collection/login/\1|p' /tmp/ss/search.txt > /tmp/ss/path.txt
busybox sh /t/check.sh item-path /tmp/ss/path.txt has 'login/[0-9a-f]{32}$'

echo SS phase other
su tester /opt/other/secret-tool lookup app chat > /tmp/ss/other.txt 2>&1
busybox sh /t/check.sh other-app-lookup /tmp/ss/other.txt empty
su tester /opt/other/secret-tool search --all app chat > /tmp/ss/other.txt 2>&1
busybox sh /t/check.sh other-app-search /tmp/ss/other.txt lacks 'attribute|secret|label'
su tester /opt/other/secret-tool clear app chat
su tester /opt/other/attacker /tmp/ss/path.txt
su tester /usr/bin/secret-tool lookup app chat > /tmp/ss/lookup.txt
busybox sh /t/check.sh own-item-untouched /tmp/ss/lookup.txt same /t/a2.txt
su tester /usr/bin/probe vault 'op=list;'
su tester /usr/bin/probe vault 'op=appfind;owner=compat:secret-.0000000000000000;'

echo SS phase cancel
su tester /bin/vaultctl lock
echo SS ask cancel
su tester /usr/bin/secret-tool lookup app chat > /tmp/ss/locked.txt 2> /tmp/ss/locked.err
busybox sh /t/check.sh cancel-gives-nothing /tmp/ss/locked.txt empty
busybox sh /t/check.sh cancel-is-an-error /tmp/ss/locked.err has 'locked'
busybox sed 's/^/SS err /' /tmp/ss/locked.err

echo SS phase restart
lxapp secdemo stop
su tester /usr/bin/probe run /bin/vaultctl status
busybox killall vaultd
# 30 s: a dead task keeps its bus name until it is reaped, and this shell does not reap (init does, at once). It is also
# how long secretd does not ask again after a "no".
sleep 33
vaultd /secrets &
sleep 2
busybox rm -f /var/log/lx-secdemo.log
echo SS ask unlock
lxapp secdemo start
busybox sh /t/wait.sh /var/log/lx-secdemo.log 'SECDEMO done' 240
busybox grep -hE '^(SECDEMO|xdg|lx|secretd|portald)' /var/log/lx-secdemo.log > /tmp/ss/second.txt
busybox sed 's/^/SS log /' /tmp/ss/second.txt
busybox sh /t/check.sh electron-decrypts-after-restart /tmp/ss/second.txt has 'decrypted=true'
su tester /usr/bin/secret-tool lookup app chat > /tmp/ss/lookup.txt
busybox sh /t/check.sh lookup-after-restart /tmp/ss/lookup.txt same /t/a2.txt

echo SS phase clear
su tester /usr/bin/secret-tool clear app chat
su tester /usr/bin/secret-tool lookup app chat > /tmp/ss/lookup.txt 2>&1
busybox sh /t/check.sh cleared /tmp/ss/lookup.txt empty
su tester /bin/vaultctl status
busybox sh /t/logs.sh > /tmp/ss/logs.txt
busybox sh /t/check.sh logs-collected /tmp/ss/logs.txt has 'SECDEMO done'
busybox sh /t/check.sh no-secret-in-logs /tmp/ss/logs.txt lacks 'first-7391|second-8402|electron-plain'
lxapp secdemo stop
echo SS end
