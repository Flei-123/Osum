orientbus serve 2000000 &
sleep -m 300
stored serve 2000000 &
sleep 1
setsess 1000
act call store.refresh
act confirm last
sleep 6
echo ==INSTALL==
act call store.install name=dev-all
act confirm last
sleep 5
while act call store.status | grep busy=1 > /dev/null
do
  sleep 15
done
act call store.status
opk list
ls /usr/bin/env /usr/bin/git /usr/bin/python3 /usr/bin/gcc /usr/bin/make /usr/bin/node /usr/bin/npm /usr/bin/ssh /usr/bin/bash
df
echo ==INSTALLED==
cat /etc/ssl/roots.pem >> /etc/ssl/certs/ca-certificates.crt
su tester sh < /t/work.sh
echo ==OLDSHELL==
su tester oldsh < /t/old.sh
echo ==REMOVE==
act call store.remove name=dev-c
act confirm last
sleep 5
while act call store.status | grep busy=1 > /dev/null
do
  sleep 5
done
act call store.status
opk list
which gcc make git
echo ==FINISHED==
