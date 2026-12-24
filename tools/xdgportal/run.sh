#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate `xdgportal` (host only): portald against the reference dbus-daemon, driven by GDBus, with a fake picker.
# Counter-proof: without portald the portal name has no owner. The guest part is tools/xdgportal/qemu.sh.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
. tools/lib/summary.sh
export FIRNLIB="$PWD/lib"
T=$(mktemp -d)
BUS_PID=""
SERVICE_PID=""
cleanup() {
    summary_guard
    [ -n "$SERVICE_PID" ] && kill "$SERVICE_PID" 2>/dev/null
    [ -n "$BUS_PID" ] && kill "$BUS_PID" 2>/dev/null
    rm -rf "$T"
}
trap cleanup EXIT
summary_begin XDGPORTAL
pass=0; fail=0
ok() { pass=$((pass + 1)); printf '  OK    %s\n' "$*"; }
bad() { fail=$((fail + 1)); printf '  FAIL  %s\n' "$*"; }
for tool in dbus-daemon gdbus; do
    command -v "$tool" > /dev/null || { echo "XDGPORTAL: skipped, $tool is missing"; summary_note skipped; exit 0; }
done

# A native program reads its arguments from OrientOS's argument page; on the host hostcrt supplies them instead.
as --64 -o "$T/hostcrt.o" tools/k11/hostcrt.s \
    && "$FIRNC" --profile=app -c kernel/user/portald.fi -o "$T/portald.o" > "$T/build.log" 2>&1 \
    && objcopy --redefine-sym _start=firn_start "$T/portald.o" \
    && ld -T kernel/user/user.ld --defsym=USER_ENTRY=_F0.u_start -o "$T/portald" "$T/hostcrt.o" "$T/portald.o" >> "$T/build.log" 2>&1 \
    && ok "portald builds" || { bad "portald build"; tail -10 "$T/build.log"; summary_emit "$pass" "$fail"; exit 1; }

dbus-daemon --session --nofork --nopidfile --address="unix:path=$T/bus" > "$T/bus.log" 2>&1 &
BUS_PID=$!
for _ in $(seq 50); do [ -S "$T/bus" ] && break; sleep 0.1; done

owner() { gdbus call --address "unix:path=$T/bus" --dest org.freedesktop.DBus --object-path /org/freedesktop/DBus \
    --method org.freedesktop.DBus.NameHasOwner "$1" 2>/dev/null; }
[ "$(owner org.freedesktop.portal.Desktop)" = "(false,)" ] && ok "counter-proof: without portald there is no portal" || bad "portal name before portald"

# The fake picker records its arguments, prints a path and honours titles that ask for cancel or for staying open.
cat > "$T/picker" <<PICKER
#!/bin/sh
printf '%s\n' "\$@" > "$T/picker.log"
case "\$*" in
*--title=cancel*) exit 1 ;;
*--title=hang*) echo \$\$ > "$T/picker.log.pid"; exec sleep 30 ;;
esac
echo '/home/u/My File.txt'
PICKER
chmod +x "$T/picker"
"$T/portald" "$T/bus" /home/u "$T/picker" 2> "$T/portald.log" &
SERVICE_PID=$!
for _ in $(seq 50); do [ "$(owner org.freedesktop.portal.Desktop)" = "(true,)" ] && break; sleep 0.1; done
[ "$(owner org.freedesktop.portal.Desktop)" = "(true,)" ] && ok "portald owns org.freedesktop.portal.Desktop" || bad "no portal name"
[ "$(owner org.freedesktop.Notifications)" = "(true,)" ] && ok "portald owns org.freedesktop.Notifications" || bad "no notification name"

timeout 60 python3 -I tools/xdgportal/client.py "unix:path=$T/bus" "$T/picker.log" | tee "$T/client.log"
[ "${PIPESTATUS[0]}" -eq 0 ] || fail=$((fail + 1))
pass=$((pass + $(grep -c '^  OK' "$T/client.log")))
fail=$((fail + $(grep -c '^  FAIL' "$T/client.log")))
grep -q '^portald: notification: Hello: World$' "$T/portald.log" && ok "Notify posts 'summary: body' to the system ring" || bad "no notification line: $(cat "$T/portald.log")"
grep -q '^portald: notification: From GLib: portal$' "$T/portald.log" && ok "AddNotification posts title and body to the same ring" || bad "no portal notification line"
kill -0 "$SERVICE_PID" 2>/dev/null && ok "portald survived the whole run" || bad "portald died: $(tail -3 "$T/portald.log")"
summary_emit "$pass" "$fail"
