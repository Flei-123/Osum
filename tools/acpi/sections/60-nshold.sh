# SPDX-License-Identifier: GPL-2.0-only
# The held namespace must survive many /proc/acpi reads. Every read walks all
# `_HID` nodes; a read that keeps its AML frame fills the 1 MiB arena heap and
# the device list silently becomes empty (devmgr lost its ACPI rows).
READS=${ACPI_NSHOLD_READS:-250}
mkdir -p "$D/bin"
if ! bash tools/sync/build.sh "$D/bin" 0 sh echo cat > "$D/ubuild.txt" 2>&1; then
    printf '  FAIL  user programs build\n'; echo fail >> "$RESULTS"; exit 0
fi
{
    echo "echo ==FIRST=="
    echo "cat /proc/acpi"
    echo "echo ==LOOP=="
    i=0
    while [ "$i" -lt "$READS" ]; do echo "cat /proc/acpi"; i=$((i + 1)); done
    echo "echo ==LAST=="
    echo "cat /proc/acpi"
    echo "echo ==END=="
} > "$D/s.sh"
bash tools/mkfsfi/mkfs.sh build "$D/p.img" 20000 /bin/ /etc/ /run/ /tmp/ /t/ /proc/ /dev/ /system/ /var/ \
    "/bin/sh=$D/bin/sh.elf" "/bin/echo=$D/bin/echo.elf" "/bin/cat=$D/bin/cat.elf" \
    "/t/s.sh=$D/s.sh" > "$D/mkfs.txt" 2>&1 || { printf '  FAIL  mkfs\n'; echo fail >> "$RESULTS"; exit 0; }
ACPI_MEM=512 qrun "$K" nshold "osum vfs nokbd nosched script=sh /t/s.sh;exit" \
    -drive "file=$D/p.img,format=raw,if=ide,index=0"
tr -cd '\11\12\15\40-\176' < "$D/nshold.txt" | tr -d '\r' > "$D/nsholdc.txt"
sed -n '/^==FIRST==$/,/^==LOOP==$/p' "$D/nsholdc.txt" > "$D/nsfirst.txt"
sed -n '/^==LAST==$/,/^==END==$/p' "$D/nsholdc.txt" > "$D/nslast.txt"
FIRST=$(grep -vc '^==' "$D/nsfirst.txt" || true)
LAST=$(grep -vc '^==' "$D/nslast.txt" || true)
chk_ge "nshold: first read lists the devices" 6 "$FIRST"
chk "nshold: last read after $READS reads lists the same lines" "$FIRST" "$LAST"
chk "nshold: kernel finished" 21 "$(cat "$D/nshold.rc")"
