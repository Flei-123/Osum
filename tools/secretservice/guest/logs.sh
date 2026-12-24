# busybox sh logs.sh: every log file of the guest on stdout. The native sh knows no wildcards.
busybox find /var/log -type f -exec busybox cat {} +
