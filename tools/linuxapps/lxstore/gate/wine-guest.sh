# Guest side of tools/linuxapps/lxstore/gate/wine.sh.
orientbus serve 2000000 &
sleep -m 300
stored serve 2000000 &
sleep 1
setsess 1000
act call store.refresh
act confirm last
sleep 6
echo ==INSTALL==
act call store.install name=wine
act confirm last
sleep 5
while act call store.status | grep busy=1 > /dev/null
do
  sleep 10
done
act call store.status
lxapp wine status
cat /var/log/lx-linuxrt.log
echo ==EXE==
lxapp wine start /users/tester/hello.exe
echo start-rc=$?
busybox sh /t/wait.sh line hello-from-mingw
cat /run/xfx-1000/lx-wine.log
lxapp wine stop
echo ==STOPPED==
ps
echo ==MSI==
lxapp wine start /users/tester/hello.msi
echo start-rc=$?
busybox sh /t/wait.sh installed
cat /run/xfx-1000/lx-wine.log
lxapp wine stop
echo ==RUN==
busybox sh /t/wait.sh run-installed
lxapp wine stop
echo ==OPEN==
busybox sh /t/wait.sh open /users/tester/hello.exe
if test -f /users/tester/app.exe
then
  echo ==APP==
  open /users/tester/app.exe
  echo open-rc=$?
  sleep 240
  echo ==SHOT-app==
  sleep 20
  cat /run/xfx-1000/lx-wine.log | tail -n 60
  ps
  lxapp wine stop
fi
echo ==REMOVE==
lxapp wine stop
act call store.remove name=wine
act confirm last
sleep 5
while act call store.status | grep busy=1 > /dev/null
do
  sleep 5
done
act call store.status
opk list
xfxt exists /apps/wine.osp/lx.app
xfxt exists /usr/bin/winerun
xfxt exists /usr/bin/wine64
echo ==END==
echo ==FINISHED==
