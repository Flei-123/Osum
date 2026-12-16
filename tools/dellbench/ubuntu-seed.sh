#!/usr/bin/env bash
set -eu
. "$(dirname "$0")/lib.sh"

USER_DATA=$IMAGE_DIR/user-data
META_DATA=$IMAGE_DIR/meta-data
cat > "$USER_DATA" <<'YAML'
#cloud-config
password: bench
chpasswd: { expire: false }
ssh_pwauth: true
runcmd:
  - [ systemctl, disable, --now, snapd.service, snapd.socket, unattended-upgrades.service ]
YAML
printf 'instance-id: osumbench\nlocal-hostname: ubuntu-guest\n' > "$META_DATA"
cloud-localds "$IMAGE_DIR/seed.iso" "$USER_DATA" "$META_DATA"
