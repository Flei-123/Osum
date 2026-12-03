# SPDX-License-Identifier: GPL-2.0-only
# Boot menu with one entry that runs `ota apply` and exits; osboot reads only osboot.cfg.
write_apply_cfg() {
    local cfg=$1 img=$2 netz=$3
    {
        echo "timeout 0"
        echo "default 1"
        echo
        echo "entry ${BRAND_PRODUCT}"
        echo "kernel /osum.mb"
        echo "cmdline osum vfs nokbd nosched noproc nofs noring3 $netz script=ota apply;exit"
    } > "$cfg"
    mcopy -o -i "$img@@1048576" "$cfg" ::/osboot.cfg 2>/dev/null
}
