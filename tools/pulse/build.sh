# SPDX-License-Identifier: GPL-2.0-only
# Sourced by every gate that boots the sound server: build_pulsed <out-binary> <log>
# Needs the repository root as working directory, tools/lib/firnenv.sh sourced and FIRNLIB set.

build_pulsed() {
    "$FIRNC" --profile=app -c kernel/app/pulsed.fi -o "$1.o" > "$2" 2>&1 \
        && ld -T kernel/user/user.ld -o "$1" "$1.o" >> "$2" 2>&1
}
