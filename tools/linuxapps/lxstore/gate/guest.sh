# Guest side of tools/linuxapps/lxstore/gate/run.sh; __APPS__ is replaced by the host.
orientbus serve 2000000 &
sleep -m 300
stored serve 2000000 &
sleep 1
setsess 1000
act call store.refresh
act confirm last
sleep 6
for app in __APPS__
do
  echo ==INSTALL-$app==
  act call store.install name=$app
  act confirm last
  sleep 5
  while act call store.status | grep busy=1 > /dev/null
  do
    sleep 10
  done
  act call store.status
  lxapp $app status
  echo ==START-$app==
  lxapp $app start
  echo start-rc=$?
  sleep 60
  lxapp $app status
  xfxt procs
  echo ==SHOT-$app==
  sleep 6
  cat /run/xfx-1000/lx-$app.log | tail -20
  echo ==STOP-$app==
  lxapp $app stop
  lxapp $app status
  echo ==REMOVE-$app==
  act call store.remove name=$app
  act confirm last
  sleep 5
  while act call store.status | grep busy=1 > /dev/null
  do
    sleep 5
  done
  act call store.status
  opk list
  xfxt exists /usr/share/licenses/$app
  xfxt exists /apps/$app.osp/lx.app
  echo ==KEPT-$app==
  xfxt exists /lib64/ld-linux-x86-64.so.2
  xfxt exists /usr/lib/x86_64-linux-gnu/libc.so.6
  echo ==END-$app==
done
echo ==FINISHED==
