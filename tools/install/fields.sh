# Shared by the installer GUI gates (dellfix, guiaccount, kontogui, guistick); source after tools/lib/qemu.sh.
# Clicks the account form by field name instead of a bare index, so a new entry only changes this table.
# Entry order in the installer window: account name, device name, edition, password, repeat password.
ENTRY_NAME=1
ENTRY_PASSWORD=4
ENTRY_REPEAT=5

# Screen centre "x,y" of the n-th entry rectangle in $SER, or "0,0" if the installer did not report it.
# The window sits at (40,40) with border 2 and title 20, so the client origin is (42,62).
entry_centre() {
    local rect
    rect=$(grep -aoE "installer: rect id=[0-9]+ kind=4 x=[0-9]+ y=[0-9]+ w=[0-9]+ h=[0-9]+" "$SER" | sed -n "${1}p")
    [ -n "$rect" ] || { echo "0,0"; return; }
    echo "$rect" | awk '{ split($5,a,"="); split($6,b,"="); split($7,c,"="); split($8,d,"="); printf "%d,%d", 42 + a[2] + c[2]/2, 62 + b[2] + d[2]/2 }'
}
