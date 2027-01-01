# Guest side of tools/xremote/secrets.sh.
orientbus serve 12000 &
sleep -m 300
settingsd serve 12000 &
xremoted &
sleep 2
/apps/spy.osp/bin/act watch 8000 > /tmp/events.txt &
sleep 1
act call settings.set key=remote.fixedpw value=Fix3dSecretAA
act confirm last
act call settings.set key=remote.fixed value=true
act confirm last
sleep 1
act call settings.set key=remote.password value=RunSecret4242
act confirm last
echo ==PERSON==
act call xremote.status
act call settings.get key=remote.password
echo ==SETTINGS==
/apps/settings.osp/bin/act call xremote.status
/apps/settings.osp/bin/act call settings.get key=remote.password
echo ==XREMOTE==
/apps/xremote.osp/bin/act whoami
/apps/xremote.osp/bin/act call xremote.status
/apps/xremote.osp/bin/act call settings.get key=remote.password
echo ==SPY==
/apps/spy.osp/bin/act whoami
/apps/spy.osp/bin/act call xremote.status
/apps/spy.osp/bin/act call settings.get key=remote.password
/apps/spy.osp/bin/act call settings.get key=remote.fixedpw
/apps/spy.osp/bin/act call settings.list area=remote
/apps/spy.osp/bin/act call settings.set key=remote.password value=guess1234 --dry
/apps/spy.osp/bin/act call settings.set key=remote.fixedpw value=guess1234 --dry
/apps/spy.osp/bin/act call settings.history
echo ==JARVIS==
act call xremote.status --as jarvis
act call settings.get key=remote.password --as jarvis
act call settings.list area=remote --as jarvis
echo ==MARA==
su mara /bin/act call xremote.status
su mara /bin/act call settings.get key=remote.password
su mara /bin/act call settings.list area=remote
echo ==EVENTS==
sleep 6
cat /tmp/events.txt
echo ==JOURNAL==
cat /var/log/settings.journal
echo ==END==
