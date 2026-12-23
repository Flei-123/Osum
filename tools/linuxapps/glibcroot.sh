# SPDX-License-Identifier: GPL-2.0-only
# Sourced by prep scripts: a guest root made of the Alpine minirootfs (busybox shell for the test scripts) and the
# pinned glibc runtime of tools/foreignapps. Needs REPO set to the repository root.
ALPINE_TAR=${ALPINE_TAR:-/root/fremdquellen/alpine-minirootfs-3.24.2-x86_64.tar.gz}

glibc_root_alpine() { # <root>
    mkdir -p "$1"
    tar -xzf "$ALPINE_TAR" -C "$1"
    cp /etc/resolv.conf "$1/etc/resolv.conf"
}

# The runtime is staged into its own tree first: its links would otherwise be followed into the Alpine tree.
glibc_root_runtime() { # <workdir> <root>
    mkdir -p "$1/runtime" "$1/debcache"
    python3 -I - "$REPO" "$1" <<'PY'
import sys
sys.path.insert(0, sys.argv[1] + "/tools/foreignapps/runtime")
import mkruntime
mkruntime.build_stage(sys.argv[2] + "/debcache", sys.argv[2] + "/runtime")
PY
    cp -a "$1/runtime/." "$2/"
    rm -rf "$1/runtime"
}

glibc_root_spec() { # <root> <spec.txt>
    python3 -I "$REPO/tools/linuxapps/mkroot.py" "$1" "$2" --base --tree /usr/share --tree /usr/lib \
        --tree /usr/libexec --tree /usr/lib64 --tree /lib64 --tree /lib/x86_64-linux-gnu --tree /opt --tree /usr/bin --tree /etc
}
