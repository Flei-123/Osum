#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/summary.sh; summary_begin APPSYMBOL
trap 'summary_guard; summary_exit_status || exit 1' EXIT
trap 'exit 1' HUP INT TERM
if python3 -I tools/appsymbol/check.py; then
    summary_emit 1 0 1
else
    summary_emit 0 1 1
fi
