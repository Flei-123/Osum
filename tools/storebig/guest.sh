# Guest side of tools/storebig/run.sh: install the big package and poll every two seconds.
orientbus serve 2000000 &
sleep -m 300
stored serve 2000000 &
sleep 1
setsess 1000
act call store.refresh
act confirm last
sleep 6
act call store.install name=firefox
act confirm last
sleep 3
while act call store.status | grep busy=1 > /dev/null
do
  echo ==POLL==
  cat /proc/uptime
  grep MemFree /proc/meminfo
  ls /usr/share/xfx
  sleep 2
done
act call store.status
cat /var/log/xfx.log
ls -l /usr/share/xfx
ls /usr/lib/firefox
opk list | grep firefox && echo ==INSTALLED==
sync
echo ==FINISHED==
