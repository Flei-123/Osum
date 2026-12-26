echo "GPUTRI begin"
ls /dev/dri
/usr/bin/t_gputri gl
echo "GPUTRI strict rc=$?"
/usr/bin/t_gputri gl --allow-software
echo "GPUTRI software rc=$?"
/usr/bin/t_gputri gl --allow-software --inject-fault
echo "GPUTRI injected rc=$?"
echo FX-END
