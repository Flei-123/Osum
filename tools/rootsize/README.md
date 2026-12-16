# rootsize

Static check of a built image directory: root inode count and root partition size.
`VM_IMAGE=1 bash tools/usbimg/build.sh <dir>` then `bash tools/rootsize/run.sh <dir>`.
With `ROOTSIZE_GROWN=<root.img after first boot>` it also checks that the file system grew into the partition (the `fsgrow` inittab entry runs `ota system grow`).
