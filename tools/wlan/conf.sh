#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/wlan/conf.sh -- /etc/wlan.conf (lib/wlan/wlanconf.fi) and the state machine that joins, retries and watches the
# link (lib/wlan/autojoin.fi), run over the join harness.
#
# Usage: bash tools/wlan/conf.sh        (about 30 s)
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
. tools/wlan/libmutant.sh
D=$(mktemp -d); trap 'rm -rf "$D"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
echo "== wlanconf: /etc/wlan.conf, PMK, autostart state machine =="
lib_judge tools/wlan/join.fi tools/wlan/conf.py
lib_mutants tools/wlan/join.fi tools/wlan/conf.py <<'EOF'
s/(\*c).psk_len < PSK_MIN/false/@short password accepted@wlanconf.fi
s/const PSK_MAX: usize = 63/const PSK_MAX: usize = 64/@64-character password accepted@wlanconf.fi
s/const SSID_MAX: usize = 32/const SSID_MAX: usize = 33/@33-character name accepted@wlanconf.fi
s/== 13 as u8) { n = n - 1 }/== 99 as u8) { n = n - 1 }/@CR not stripped@wlanconf.fi
/^fn conf_clear/,/^}/s/(\*c).psk\[i\] = 0 as u8/(*c).psk[i] = (*c).psk[i]/@password not wiped@wlanconf.fi
s/if !(\*c).have_psk { return E_CONF_NO_PSK }/if false { return E_CONF_NO_PSK }/@missing password line accepted@wlanconf.fi
s/if s > cap { s = cap }/if false { s = s }/@backoff without cap@autojoin.fi
s/if s == 0 { s = BACKOFF_MIN } else { s = s \* 2 }/s = BACKOFF_MIN/@backoff does not grow@autojoin.fi
s/(\*a).state = AS_UP/(*a).state = AS_RETRY/@success not reported@autojoin.fi
s/if (\*a).probes >= LINK_PROBE_TRIES { return LC_LOST }/if true { return LC_LOST }/@first unanswered probe ends the link@autojoin.fi
EOF
echo "RESULT pass=$pass fail=$fail"
[ "$fail" -eq 0 ]
