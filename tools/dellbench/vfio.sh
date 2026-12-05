#!/usr/bin/env bash
set -u
. "$(dirname "$0")/lib.sh"

driver_of() {
    local link=/sys/bus/pci/devices/$1/driver
    [ -L "$link" ] && basename "$(readlink "$link")"
}

bind_vfio() {
    local bdf=$1
    [ "$(driver_of "$bdf")" = vfio-pci ] && return 0
    modprobe vfio-pci || die "vfio-pci module missing"
    echo vfio-pci > "/sys/bus/pci/devices/$bdf/driver_override"
    [ -n "$(driver_of "$bdf")" ] && echo "$bdf" > "/sys/bus/pci/devices/$bdf/driver/unbind"
    echo "$bdf" > /sys/bus/pci/drivers_probe
    [ "$(driver_of "$bdf")" = vfio-pci ] || die "$bdf did not bind to vfio-pci"
    log "bound $bdf to vfio-pci"
}

release_vfio() {
    local bdf=$1
    [ "$(driver_of "$bdf")" = vfio-pci ] && echo "$bdf" > "/sys/bus/pci/devices/$bdf/driver/unbind"
    echo > "/sys/bus/pci/devices/$bdf/driver_override"
    echo "$bdf" > /sys/bus/pci/drivers_probe
    log "released $bdf to host driver: $(driver_of "$bdf")"
}

show_routing() {
    for reg in d0 d4 d8 dc; do printf '%s=%s ' "$reg" "$(setpci -s "${1#0000:}" "$reg.l")"; done
    echo
}

case ${1:-} in
    bind) bind_vfio "${2:-$XHCI_BDF}" ;;
    release) release_vfio "${2:-$XHCI_BDF}" ;;
    routing) show_routing "${2:-$XHCI_BDF}" ;;
    driver) driver_of "${2:-$XHCI_BDF}" ;;
    *) die "usage: vfio.sh bind|release|routing|driver [bdf]" ;;
esac
