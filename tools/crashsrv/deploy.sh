#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/crashsrv/deploy.sh -- install the collector to /srv/crashsrv and (re)start crashsrv.service.
set -euo pipefail
cd "$(dirname "$0")"
install -d /srv/crashsrv /root/jarvis/data/crashreports
install -m 0644 crashstore.py crashlist.py README.md /srv/crashsrv/
install -m 0755 crashsrv.py /srv/crashsrv/
install -m 0644 crashsrv.service /etc/systemd/system/crashsrv.service
systemctl daemon-reload
systemctl enable crashsrv.service
systemctl restart crashsrv.service
sleep 1
systemctl is-active crashsrv.service
