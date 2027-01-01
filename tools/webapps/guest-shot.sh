taskbar &
chmod 777 /tmp
/bin/xfxt sess 1000
/apps/onenote.osp/start
echo WEBAPP-RC=$?
sleep 400
echo WEBAPP-LOG
cat /run/xfx-1000/web-onenote.log
echo FX-END
