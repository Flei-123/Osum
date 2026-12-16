#!/bin/busybox sh
# Freeze soak logger for OrientOS devices (runs ON the device, started via the bridge).
# usage: /bin/busybox sh /tmp/soak.sh <rounds> <interval_s> <tag>
# Three klog lines per round (soak1 system, soak2 GPU blit, soak3 GPU compositor), then
# `klog -x` forces the klog save with a block flush (the path klogd uses every 5 s). After a
# freeze + power reset the last lines sit in /var/log/klog.N and show load, temperature, GPU
# counters and the Wi-Fi state right before the freeze; vblank/flip counters tell whether the
# display pipeline was still alive. KL_WRITE cuts a message at 95 characters, hence 3 lines.
BB=/bin/busybox
BLIT_KEYS="vblank_count flip_count blit_hangs blit_resets blit_strikes"
COMP_KEYS="blit_submits comp_status comp_ops comp_fills comp_fallbacks"
ROUNDS=${1:-2880}
INTERVAL=${2:-10}
TAG=${3:-soak}

# Prints "key=value " for the given keys of /proc/intelgpu.
gpu_keys() {
  $BB awk -F= -v keys="$1" 'BEGIN { n = split(keys, k, " "); for (i = 1; i <= n; i++) want[k[i]] = 1 } ($1 in want) { printf "%s=%s ", $1, $2 }' /proc/intelgpu
}

/bin/klog -a "soak start tag=$TAG rounds=$ROUNDS every=${INTERVAL}s words=$($BB grep -o -E 'intelgpu[a-z0-9]*' /proc/cmdline | $BB tr '\n' ',')" > /dev/null
/bin/klog -x > /dev/null

n=0
while [ $n -lt $ROUNDS ]; do
  up=$($BB cut -d' ' -f1 /proc/uptime)
  load=$($BB cut -d' ' -f1-3 /proc/loadavg)
  cpu=$($BB awk '/CPUZ/ { split($3, t, "="); print t[2] }' /proc/thermal)
  # The (^| ) anchor keeps init_alive/rt_alive out of the match.
  wlan=$($BB grep -o -E '(^| )(phase|alive|err)=[a-z0-9]+' /proc/wlan | $BB tr '\n' ' ')
  /bin/klog -a "soak1 $TAG up=$up load=$load cpu=$cpu $wlan" > /dev/null
  /bin/klog -a "soak2 $(gpu_keys "$BLIT_KEYS")" > /dev/null
  /bin/klog -a "soak3 $(gpu_keys "$COMP_KEYS")" > /dev/null
  /bin/klog -x > /dev/null
  n=$((n + 1))
  $BB sleep $INTERVAL
done
/bin/klog -a "soak end tag=$TAG rounds=$n" > /dev/null
/bin/klog -x > /dev/null
