#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
import glob
import os
import re
import sys

# Default tree relative to this script, so the map can be checked from any working directory.
DEFAULT_KERNEL_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "kernel")

REGIONS = [
    ("IDT",        "kstate.fi", "IDT_OFF",        "0x1000"),
    ("BITMAP",     "kstate.fi", "BITMAP_OFF",     "BITMAP_BYTES"),
    ("PT",         "kstate.fi", "PT_OFF",         "0x2000"),
    ("EXT4",       "kstate.fi", "EXT4_OFF",       "EXT4_MAX"),
    ("NTFS",       "kstate.fi", "NTFS_OFF",       "NTFS_MAX"),
    ("EXFAT",      "kstate.fi", "EXFAT_OFF",      "EXFAT_MAX"),
    ("TASK",       "kstate.fi", "TASK_OFF",       "TASK_BYTES * MAX_TASKS"),
    ("BLOCK",      "kstate.fi", "BLOCK_OFF",      "BLOCK_MAX"),
    ("NAME",       "kstate.fi", "NAME_OFF",       "NAME_MAX"),
    ("FS",         "kstate.fi", "FS_OFF",         "FS_MAX"),
    ("ELF",        "kstate.fi", "ELF_OFF",        "ELF_MAX"),
    ("PCI_SCALARS","pci.fi",    "K2_SCALARS",     "0x2000"),
    ("NVME_ASQ",   "nvme.fi",   "ASQ_OFF",        "0x1000"),
    ("NVME_ACQ",   "nvme.fi",   "ACQ_OFF",        "0x1000"),
    ("NVME_IOSQ",  "nvme.fi",   "IOSQ_OFF",       "0x1000"),
    ("NVME_IOCQ",  "nvme.fi",   "IOCQ_OFF",       "0x1000"),
    ("NVME_ID",    "nvme.fi",   "ID_OFF",         "0x1000"),
    ("NVME_BUF_A", "nvme.fi",   "BUF_A",          "0x1000"),
    ("NVME_BUF_B", "nvme.fi",   "BUF_B",          "0x1000"),
    ("HIDREP_FLD", "hidrep.fi", "FLD_OFF",       "MAX_DEV * FLD_STRIDE"),
    ("HIDREP_SUM", "hidrep.fi", "SUM_OFF",       "MAX_DEV * SUM_BYTES"),
    ("HIDREP_RAW", "hidrep.fi", "RAW_OFF",       "MAX_DEV * RAW_MAX"),
    ("HIDIN",      "hidin.fi",  "IN_OFF",        "0x2000"),
    ("I2CHID",     "i2chid.fi", "I2C_OFF",       "0x1000"),
    ("R3D",        "r3dsoft.fi", "R3D_OFF",      "R3D_MAX"),
    ("I2CBUF",     "i2chid.fi", "BUF_OFF",       "0x1000"),
    ("AHCI",       "ahci_defs.fi",   "AHCI_OFF",       "0x1000"),
    ("AHCI_ID",    "ahci_defs.fi",   "AHCI_ID_OFF",    "0x1000"),
    ("AHCI_BUF_A", "ahci_defs.fi",   "AHCI_BUFA_OFF",  "0x1000"),
    ("AHCI_BUF_B", "ahci_defs.fi",   "AHCI_BUFB_OFF",  "0x1000"),
    ("AHCI_SC",    "ahci_defs.fi",   "AHCI_SC_OFF",    "0x1000"),
    ("CPU",        "kstate.fi", "CPU_OFF",        "CPU_BYTES * MAX_CPUS"),
    ("LOCK",       "kstate.fi", "LOCK_OFF",       "LOCK_BYTES * LOCK_COUNT"),
    ("CPUX",       "kstate.fi", "CPUX_OFF",       "CPUX_BYTES * MAX_CPUS"),
    ("TCPU",       "kstate.fi", "TCPU_OFF",       "TCPU_BYTES * MAX_TASKS"),
    ("CX",         "kstate.fi", "CX_OFF",         "CX_BYTES * MAX_TASKS"),
    ("SMP",        "kstate.fi", "SMP_OFF",        "SMP_MAX"),
    ("OFILE",      "kstate.fi", "OFILE_OFF",      "OFILE_MAX"),
    ("FDTAB",      "kstate.fi", "FDTAB_OFF",      "FDTAB_MAX"),
    ("CTX",        "kstate.fi", "CTX_OFF",        "CTX_MAX"),
    ("PIPEBUF",    "kstate.fi", "PIPEBUF_OFF",    "PIPEBUF_MAX"),
    ("PIPEHDR",    "kstate.fi", "PIPEHDR_OFF",    "PIPEHDR_MAX"),
    ("PIPEHDR2",   "kstate.fi", "PIPEHDR2_OFF",   "PIPEHDR2_MAX"),
    ("PIPEBUF2",   "kstate.fi", "PIPEBUF2_OFF",   "PIPEBUF2_MAX"),
    ("TRACE",      "kstate.fi", "TRACE_OFF",      "TRACE_MAX"),
    ("CONSOLE",    "kstate.fi", "CONSOLE_OFF",    "CONSOLE_MAX"),
    ("EARG",       "kstate.fi", "EARG_OFF",       "EARG_MAX"),
    ("LOAD",       "kstate.fi", "LOAD_OFF",       "LOAD_MAX"),
    ("UIO",        "kstate.fi", "UIO_OFF",        "UIO_MAX"),
    ("CAP",        "kstate.fi", "CAP_OFF",        "CAP_MAX"),
    ("CAP_NONCE",  "kstate.fi", "CAP_NONCE_OFF",  "CAP_NONCE_MAX"),
    ("SIG",        "kstate.fi", "SIG_OFF",        "SIGCTX_OFF - SIG_OFF"),
    ("SIGCTX",     "kstate.fi", "SIGCTX_OFF",     "SIGCTX_BYTES * MAX_TASKS"),
    ("SIGRT",      "kstate.fi", "SIGRT_OFF",      "SIGRT_TASK * MAX_TASKS"),
    ("EXE",        "kstate.fi", "EXE_OFF",        "EXE_SLOT * MAX_TASKS"),
    ("BUSBOX",     "kstate.fi", "BUSBOX_OFF",     "BUSBOX_MAX"),
    ("INETSOCK",   "kstate.fi", "INETSOCK_OFF",   "INETSOCK_MAX"),
    ("NMSOCK",     "kstate.fi", "NMSOCK_OFF",     "NMSOCK_MAX"),
    ("SHMN",       "kstate.fi", "SHMN_OFF",       "SHMN_MAX"),
    ("TTY",        "kstate.fi", "TTY_OFF",        "TTY_MAX"),
    ("TTY2",       "kstate.fi", "TTY2_OFF",       "TTY2_MAX"),
    ("RAND",       "kstate.fi", "RANDOM_OFF",       "RANDOM_MAX"),
    ("FB",         "kstate.fi", "FB_OFF",         "FB_MAX"),
    ("K11",        "kstate.fi", "K11_OFF",        "K11_MAX"),
    ("MOUSE",      "kstate.fi", "MOUSE_OFF",      "MOUSE_MAX"),
    ("WM",         "kstate.fi", "WM_OFF",         "WM_MAX"),
    ("TTF",        "kstate.fi", "TTF_OFF",        "TTF_MAX"),
    ("K16",        "kstate.fi", "K16_OFF",        "K16_MAX"),
    ("K17",        "kstate.fi", "K17_OFF",        "K17_MAX"),
    ("HV",         "hv.fi",     "HV_OFF",         "HV_MAX"),
    ("VDEV",       "hv.fi",     "VDEV_OFF",       "VDEV_MAX"),
    ("K13",        "kstate.fi", "K13_OFF",        "K13_MAX"),
    ("MU",         "kstate.fi", "MU_OFF",         "MU_MAX"),
    ("K14",        "kstate.fi", "K14_OFF",        "K14_MAX"),
    ("K14FAT",     "kstate.fi", "FAT_OFF",        "FAT_MAX"),
    ("K14PROC",    "kstate.fi", "PROCFS_OFF",     "PROCFS_MAX"),
    ("WIG",        "kstate.fi", "WIG_OFF",        "WIG_MAX"),
    ("WIGST",      "kstate.fi", "WIGST_OFF",      "WIGST_MAX"),
    ("SCANB",      "kstate.fi", "SCANB_OFF",      "SCANB_MAX"),
    ("NAMEK",      "kstate.fi", "NAMEK_OFF",      "NAMEK_MAX"),
    ("BLOCKK",     "kstate.fi", "BLOCKK_OFF",     "BLOCKK_MAX"),
    ("EARGK",      "kstate.fi", "EARGK_OFF",      "EARGK_MAX"),
    ("AX",         "kstate.fi", "AX_OFF",         "AX_MAX"),
    ("FLOCK",      "kstate.fi", "FLOCK_OFF",      "FLOCK_MAX"),
    ("WECHSEL",    "kstate.fi", "WECHSEL_OFF",    "WECHSEL_MAX"),
    ("VGPU",       "kstate.fi", "VGPU_OFF",       "VGPU_MAX"),
    ("VMSVGA",     "kstate.fi", "VMSVGA_OFF",     "VMSVGA_MAX"),
    ("WINLIST",    "kstate.fi", "WINLIST_OFF",    "WINLIST_MAX"),
    ("USOCK",      "unixsock.fi", "USOCK_OFF",   "USOCK_MAX * USOCK_BYTES"),
    ("UNAME",      "unixsock.fi", "UNAME_OFF",   "UNAME_MAX * UNAME_BYTES"),
    ("UCNT",       "mmlock.fi",   "LOCK_BASE",   "0x40"),
    ("USHM",       "unixsock.fi", "USHM_OFF",    "USHM_MAX * USHM_BYTES"),
    ("USHMPG",     "unixsock.fi", "USHMPG_OFF",  "USHM_PAGED * SHM_PAGES_MAX * 8"),
    ("UMAP",       "unixsock.fi", "UMAP_OFF",    "UMAP_MAX * UMAP_BYTES"),
    ("WLSCRATCH",  "sysconst.fi", "WL_SCRATCH",  "0x1000"),
    ("WLPATH",     "sysconst.fi", "WL_PATH",     "0x1000"),
    ("OFS3",       "kstate.fi", "OFS3_OFF",       "OFS3_MAX"),
    ("MODE",       "kstate.fi", "MODE_OFF",       "MODE_MAX"),
    ("K18",        "kstate.fi", "K18_OFF",        "K18_MAX"),
    ("PMON",       "kstate.fi", "PMON_OFF",       "PMON_MAX"),
    ("NETVIEW",    "kstate.fi", "NETVIEW_OFF",    "NETVIEW_MAX"),
    ("NETDEV",     "kstate.fi", "NETDEV_OFF",     "NETDEV_MAX"),
    ("ROOTSEL",    "rootsel.fi", "ROOT_OFF",      "ROOT_MAX"),
    ("BLKDEV",     "blkdev.fi", "BLKDEV_OFF",     "BLKDEV_MAX"),
    ("SHOT",       "kstate.fi", "SHOT_OFF",       "SHOT_MAX"),
    ("TIPP",       "kstate.fi", "TIPP_OFF",       "TIPP_MAX"),
    ("EHCI",       "ehci.fi",   "EHCI_OFF",       "EHCI_MAX"),
    ("MODUL",      "kstate.fi", "MODULE_OFF",      "MODULE_MAX"),
    ("BUS",        "kstate.fi", "BUS_OFF",        "BUS_MAX"),

    ("JR",         "kstate.fi", "JR_OFF",         "JR_MAX"),
    ("K18BATT",    "kstate.fi", "BATT_OFF",       "BATT_MAX"),
    ("AML",        "kstate.fi", "AML_OFF",        "AML_MAX"),
    ("ACPIEV",     "kstate.fi", "ACPIEV_OFF",     "ACPIEV_MAX"),
    ("DISP",       "kstate.fi", "DISP_OFF",       "DISP_MAX"),
    ("DLUT",       "kstate.fi", "DLUT_OFF",       "DLUT_MAX"),
    ("DESK",       "kstate.fi", "DSK_OFF",        "DSK_MAX"),
    ("DESKEV",     "kstate.fi", "EVR_OFF",        "EVR_MAX"),
    ("TILE",       "kstate.fi", "TILE_OFF",       "TILE_MAX"),
    ("WMPLUG",     "kstate.fi", "WMP_OFF",        "WMP_MAX"),
    ("SUSP",       "kstate.fi", "SUSP_OFF",       "SUSP_MAX"),
    ("SCHLAF",     "kstate.fi", "SCHLAF_OFF",     "SCHLAF_MAX"),
    ("WACH",       "kstate.fi", "WACH_OFF",       "WACH_MAX"),
    ("CONTAINER",  "kstate.fi", "CTR_OFF",        "CTR_MAX"),
    ("KRYPTO",     "kstate.fi", "CRYPT_OFF",      "CRYPT_MAX"),
    ("CODEC",      "kstate.fi", "CODEC_OFF",      "CODEC_MAX"),
    ("AESNI",      "kstate.fi", "AESNI_OFF",      "AESNI_MAX"),
    ("ARGON",      "kstate.fi", "ARGON_OFF",      "ARGON_MAX"),
    ("NETMON",     "kstate.fi", "NETMON_OFF",     "NETMON_MAX"),
    ("EBPF",       "kstate.fi", "EBPF_OFF",       "EBPF_MAX"),
    ("EBPFMAP",    "kstate.fi", "EBPFMAP_OFF",    "EBPFMAP_MAX"),
    ("EBPFVER",    "kstate.fi", "EBPFVER_OFF",    "EBPFVER_MAX"),
    ("EBPFHOOK",   "kstate.fi", "EBPFHOOK_OFF",   "EBPFHOOK_MAX"),
    ("SHARE",      "kstate.fi", "SHARE_OFF",      "SHARE_MAX"),
    ("HND",        "kstate.fi", "HND_OFF",        "HND_MAX"),
    ("HOBJ",       "kstate.fi", "HOBJ_OFF",       "HOBJ_MAX"),
    ("HREQ",       "kstate.fi", "HREQ_OFF",       "HREQ_MAX"),
    ("HNON",       "kstate.fi", "HNON_OFF",       "HNON_MAX"),
    ("HCNT",       "kstate.fi", "HCNT_OFF",       "HCNT_MAX"),
    ("AIO",        "kstate.fi", "AIO_OFF",        "AIO_MAX"),
    ("ACQ",        "kstate.fi", "ACQ_OFF",        "ACQ_MAX"),
    ("ASC",        "kstate.fi", "ASC_OFF",        "ASC_MAX"),
    ("APATH",      "kstate.fi", "APATH_OFF",      "APATH_MAX"),
    ("LOG",        "kstate.fi", "LOG_OFF",        "LOG_MAX"),
    ("HWID",       "kstate.fi", "HWID_OFF",       "HWID_MAX"),
    ("JRNL",       "kstate.fi", "JRNL_OFF",       "JRNL_MAX"),
    ("AUD",        "kstate.fi", "AUD_OFF",        "AUD_MAX"),
    ("HDA",        "kstate.fi", "HDA_OFF",        "HDA_MAX"),
    ("HDARING",    "kstate.fi", "HDAR_OFF",       "HDAR_MAX"),
    ("HDABDL",     "kstate.fi", "HDAB_OFF",       "HDAB_MAX"),
    ("MIX",        "kstate.fi", "MIX_OFF",        "MIX_MAX"),
    ("AUDB",       "kstate.fi", "AUDB_OFF",       "AUDB_MAX"),
    ("BLKCACHE",   "kstate.fi", "BLKC_OFF",       "BLKC_MAX"),
    ("BLKDATA",    "kstate.fi", "BLKD_OFF",       "BLKD_MAX"),
]

K17_PIECES = [
    ("xhci.fi", "SCAL_OFF",   0x400),
    ("xhci.fi", "DCBAA_OFF",  0x400),
    ("xhci.fi", "ERST_OFF",   0x40),
    ("xhci.fi", "CMD_OFF",    0x800),
    ("xhci.fi", "EVT_OFF",    0x1000),
    ("xhci.fi", "INCTX_OFF",  0x1000),
    ("xhci.fi", "SPARE_OFF",  0x1000),
    ("usbbase.fi",  "USCAL_OFF",  0x180),
    ("usbbase.fi",  "UDEV_OFF",   0x900),
    ("usbbind.fi",  "FUND_OFF",   0x280),
    ("usbbase.fi",  "DESC_OFF",   0x200),
    ("usbdevclass.fi",  "REPORT_OFF", 0x180),
    ("usbbind.fi",  "CBW_OFF",    0x40),
    ("usbbind.fi",  "CSW_OFF",    0x40),
    ("usbbind.fi",  "BLK_OFF",    0x200),
    ("usbbase.fi",  "HUB_OFF",    0x100),
    ("usbdevclass.fi",  "ISO_BUF_OFF", 0x600),
]

EXT4_PIECES = [
    ("ext4.fi", "SB_OFF",   0x400),
    ("ext4.fi", "NODE_OFF", 0x380),
    ("ext4.fi", "BLKBUF",   0x1000),
    ("ext4.fi", "NODEBUF",  0x1000),
    ("ext4.fi", "INOBUF",   0x200),
    ("ext4.fi", "SECBUF",   0x200),
    ("ext4.fi", "NAMBUF",   0x100),
]

NTFS_PIECES = [
    ("ntfs.fi", "SB_OFF",   0x400),
    ("ntfs.fi", "NODE_OFF", 0x380),
    ("ntfs.fi", "MFTBUF",   0x1000),
    ("ntfs.fi", "IDXBUF",   0x1000),
    ("ntfs.fi", "DATBUF",   0x200),
    ("ntfs.fi", "NAMBUF",   0x100),
    ("ntfs.fi", "CNVBUF",   0x100),
]

EXFAT_PIECES = [
    ("exfat.fi", "SB_OFF",    0x400),
    ("exfat.fi", "NODE_OFF",  0x900),
    ("exfat.fi", "FATBUF",    0x200),
    ("exfat.fi", "DIRBUF",    0x200),
    ("exfat.fi", "DATBUF",    0x200),
    ("exfat.fi", "BMPBUF",    0x200),
    ("exfat.fi", "SETBUF",    0x300),
    ("exfat.fi", "CMPBUF",    0x80),
    ("exfat.fi", "NAMBUF",    0x80),
    ("exfat.fi", "CACHE_OFF", 0x80),
    ("exfat.fi", "CACHE_RR",  0x8),
]

EHCI_PIECES = [
    ("ehci.fi", "PF_OFF",   0x1000),
    ("ehci.fi", "SCAL_OFF", 0x200),
    ("ehci.fi", "QH_OFF",   0x180),
    ("ehci.fi", "QTD_OFF",  0x400),
    ("ehci.fi", "DEV_OFF",  0x200),
    ("ehci.fi", "BUF_OFF",  0xC00),
]

NO_KDATA = {
    ("pci.fi", "PM_CSR_OFF"),
    ("xhci.fi", "PCI_COMMAND_OFF"),
    ("fb.fi", "FB_OFF"),
    ("fb.fi", "FONT_OFF"),
    ("fb.fi", "VMS_OFF"),
    ("inet.fi", "SOCK_OFF"),
    ("inet.fi", "ARP_OFF"),
    ("inet.fi", "ICMP_OFF"),
    ("virtio.fi", "RXD_OFF"),
    ("virtio.fi", "RXA_OFF"),
    ("virtio.fi", "RXU_OFF"),
    ("virtio.fi", "TXD_OFF"),
    ("virtio.fi", "TXA_OFF"),
    ("virtio.fi", "TXU_OFF"),
    ("virtio.fi", "RXB_OFF"),
    ("virtio.fi", "TXB_OFF"),
    ("ttf.fi", "A_HEAP"),
    ("wmlayout.fi", "W_OFF"),
    ("wig.fi", "CLIP_OFF"),
    ("wig.fi", "STAGE_OFF"),
    ("vmode.fi", "LUT_OFF"),
    ("vmode.fi", "EDID_OFF"),
    ("vmode.fi", "LIST_OFF"),
    ("kstate.fi", "FSG_OFF"),
    ("kstate.fi", "JRNL_OFF"),
    ("kstate.fi", "OP_NAME"),
    ("kstate.fi", "OP_NAME2"),
    ("kstate.fi", "OP_OLD"),
    ("kstate.fi", "OP_NEW"),
    ("kstate.fi", "OP_PATH"),
    ("kstate.fi", "OP_WORK"),
    ("kstate.fi", "OP_BUILD"),
    ("kstate.fi", "OP_LINK"),
    ("kstate.fi", "OP_TMP"),
    ("kstate.fi", "OP_ENT"),
    ("fs.fi", "G_INODES"),
    ("fs.fi", "G_DATA"),
    ("fs.fi", "G_BMSTART"),
    ("fs.fi", "G_BMBLOCKS"),
    ("fs.fi", "G_ITABLE"),
    ("fs.fi", "G_ISIZE"),
    ("fs.fi", "G_IPB"),
    ("fs.fi", "G_DIRENT"),
    ("fs.fi", "G_NAMELEN"),
    ("fs.fi", "G_HINT"),
    ("nidx.fi", "H_BASE"),
    ("hv.fi", "CNT_OFF"),
    ("hv.fi", "VAL_OFF"),
    ("hv.fi", "VM_OFF"),
    ("hv.fi", "GPR_OFF"),
    ("virtio.fi", "C_QNOTIFY_OFF"),
    ("mnt.fi", "MNT_OFF"),
    ("part.fi", "PART_OFF"),
    ("part.fi", "SECT_OFF"),
    ("ofs.fi", "SCRATCH_OFF"),
    ("fat.fi", "SB_OFF"),
    ("fat.fi", "NODE_OFF"),
    ("fat.fi", "CACHE_OFF"),
    # Not offsets at all, the _OFF suffix is a name clash: a failure-step id ("reset: controller off")
    # and a byte offset inside an ACPI GPIO resource descriptor.
    ("nvme.fi", "F_RESET_OFF"),
    ("i2chid.fi", "GPIO_SRC_MIN_OFF"),
}
for _d, _k, _n in K17_PIECES:
    NO_KDATA.add((_d, _k))
for _d, _k, _n in EHCI_PIECES:
    NO_KDATA.add((_d, _k))

def read_constants(path):
    source = open(path, "r", encoding="utf-8").read()
    values = {}
    for name, rest in re.findall(
            r"^const ([A-Za-z_0-9]+): u64 = (.+)$", source, re.M):
        rest = rest.split("//")[0].strip()
        values[name] = rest
    return values

def value(values, expr, depth=0):
    if depth > 8:
        raise ValueError("constants form a cycle: %s" % expr)
    t = expr.strip()
    if re.fullmatch(r"(0x[0-9A-Fa-f]+|\d+)", t):
        return int(t, 0)
    if re.fullmatch(r"[A-Za-z_0-9]+", t):
        if t not in values:
            raise ValueError("unknown constant %s" % t)
        return value(values, values[t], depth + 1)
    if not re.fullmatch(r"[A-Za-z_0-9 +\-*()x]+", t):
        raise ValueError("not a computable expression: %s" % expr)
    substituted = re.sub(r"0[xX][0-9A-Fa-f]+",
                     lambda m: str(int(m.group(0), 16)), t)
    substituted = re.sub(r"[A-Za-z_][A-Za-z_0-9]*",
                     lambda m: str(value(values, m.group(0), depth + 1)), substituted)
    return int(eval(substituted, {"__builtins__": {}}, {}))  # noqa: S307

def all_fi(kdir):
    found = []
    for root_dir, subdirs, names in os.walk(kdir):
        subdirs[:] = [v for v in subdirs if v not in ("user", "app")]
        for n in names:
            if n.endswith(".fi"):
                found.append(os.path.join(root_dir, n))
    return sorted(found)

def find_fi(kdir, name):
    for p in all_fi(kdir):
        if os.path.basename(p) == name:
            return p
    return None

def main():
    args = [a for a in sys.argv[1:] if a != "-v"]
    kdir = args[0] if args else DEFAULT_KERNEL_DIR
    verbose = "-v" in sys.argv

    files = {}
    for d in ("kstate.fi", "pci.fi", "nvme.fi", "fb.fi", "inet.fi",
              "ahci_defs.fi",
              "virtio.fi", "hv.fi",
              "xhci.fi", "usbbase.fi", "usbbind.fi", "usbdevbase.fi", "usbdevclass.fi", "usbdevenum.fi",
              "vfs.fi", "mnt.fi", "fat.fi", "procfs.fi", "devfs.fi",
              "ext4.fi", "ntfs.fi", "exfat.fi",
              "part.fi", "ofs.fi",
              "fs.fi",
              "rootsel.fi", "ehci.fi", "blkdev.fi",
              "hidrep.fi", "hidin.fi", "i2chid.fi",
              "r3dsoft.fi",
              "unixsock.fi", "mmlock.fi", "sys.fi", "sysconst.fi"):
        p = None
        for root_dir, subdirs, names in os.walk(kdir):
            subdirs[:] = [v for v in subdirs if v not in ("user", "app")]
            if d in names:
                p = os.path.join(root_dir, d)
                break
        if p is not None:
            files[d] = read_constants(p)
            sub = p[:-3]
            if os.path.isdir(sub):
                for f in sorted(os.listdir(sub)):
                    if f.endswith(".fi"):
                        files[d].update(read_constants(os.path.join(sub, f)))

    if "kstate.fi" not in files:
        print("memmap: no kstate.fi under %s -- pass the kernel source directory" % kdir)
        sys.exit(2)
    kdata = value(files["kstate.fi"], "KDATA_SIZE")

    pieces = []
    for name, file, start_name, size_expr in REGIONS:
        w = files[file]
        a = value(w, start_name)
        n = value(w, size_expr)
        pieces.append((a, a + n, name, file, start_name))

    errors = []

    pieces.sort()
    for i in range(len(pieces)):
        a1, e1, n1, d1, k1 = pieces[i]
        if e1 > kdata:
            errors.append("%s (%s:%s) ends at 0x%X, KDATA_SIZE is 0x%X"
                          % (n1, d1, k1, e1, kdata))
        for j in range(i + 1, len(pieces)):
            a2, e2, n2, d2, k2 = pieces[j]
            if a2 >= e1:
                break
            errors.append(
                "COLLISION: %s (%s:%s) 0x%X..0x%X  overlaps  "
                "%s (%s:%s) 0x%X..0x%X"
                % (n1, d1, k1, a1, e1, n2, d2, k2, a2, e2))

    named = {(d, k) for _, _, _, d, k in pieces}
    named |= {(d, k) for d, k, _ in EXT4_PIECES}
    named |= {(d, k) for d, k, _ in NTFS_PIECES}
    named |= {(d, k) for d, k, _ in EXFAT_PIECES}
    named |= {(file, start_name) for _, file, start_name, _ in REGIONS}
    for file, w in files.items():
        for k in w:
            if not k.endswith("_OFF"):
                continue
            if (file, k) in named or (file, k) in NO_KDATA:
                continue
            errors.append("%s:%s is in no map -- region or "
                          "explicitly no kdata (NO_KDATA)?" % (file, k))

    if "fb.fi" in files:
        a = value(files["kstate.fi"], "FB_OFF")
        b = value(files["fb.fi"], "FB_OFF")
        if a != b:
            errors.append("fb.FB_OFF is 0x%X, kstate.FB_OFF is 0x%X"
                          % (b, a))
        f = value(files["fb.fi"], "FONT_OFF")
        n = value(files["fb.fi"], "FB_MAX")
        if not (b < f < b + n):
            errors.append("FONT_OFF 0x%X is not inside FB_OFF 0x%X + 0x%X"
                          % (f, b, n))

    if "ehci.fi" in files:
        a0 = value(files["ehci.fi"], "EHCI_OFF")
        e0 = a0 + value(files["ehci.fi"], "EHCI_MAX")
        pf = value(files["ehci.fi"], "PF_OFF")
        if pf % 0x1000 != 0:
            errors.append("ehci.PF_OFF 0x%X is not 4096-aligned" % pf)
        ehci_pieces = []
        for file, k, n in EHCI_PIECES:
            if file not in files or k not in files[file]:
                errors.append("%s:%s is missing -- the EHCI map is stale"
                              % (file, k))
                continue
            a = value(files[file], k)
            if a < a0 or a + n > e0:
                errors.append(
                    "%s:%s 0x%X..0x%X lies OUTSIDE EHCI 0x%X..0x%X"
                    % (file, k, a, a + n, a0, e0))
            ehci_pieces.append((a, a + n, file, k))
        ehci_pieces.sort()
        for i in range(len(ehci_pieces)):
            a1, e1, d1, k1 = ehci_pieces[i]
            for j in range(i + 1, len(ehci_pieces)):
                a2, e2, d2, k2 = ehci_pieces[j]
                if a2 >= e1:
                    break
                errors.append(
                    "COLLISION IN EHCI: %s:%s 0x%X..0x%X overlaps "
                    "%s:%s 0x%X..0x%X" % (d1, k1, a1, e1, d2, k2, a2, e2))

    if "xhci.fi" in files and "usbbase.fi" in files:
        a0 = value(files["kstate.fi"], "K17_OFF")
        e0 = a0 + value(files["kstate.fi"], "K17_MAX")
        k17 = []
        for file, k, n in K17_PIECES:
            if file not in files or k not in files[file]:
                errors.append("%s:%s is missing -- the K17 map is stale"
                              % (file, k))
                continue
            a = value(files[file], k)
            if a < a0 or a + n > e0:
                errors.append(
                    "%s:%s 0x%X..0x%X lies OUTSIDE K17 0x%X..0x%X"
                    % (file, k, a, a + n, a0, e0))
            k17.append((a, a + n, file, k))
        k17.sort()
        for i in range(len(k17)):
            a1, e1, d1, k1 = k17[i]
            for j in range(i + 1, len(k17)):
                a2, e2, d2, k2 = k17[j]
                if a2 >= e1:
                    break
                errors.append(
                    "COLLISION IN K17: %s:%s 0x%X..0x%X overlaps "
                    "%s:%s 0x%X..0x%X" % (d1, k1, a1, e1, d2, k2, a2, e2))
        if verbose:
            print("  ---- breakdown of K17 ----")
            prev17 = a0
            for a, e, dd, kk in k17:
                if a > prev17:
                    print("       ---- free 0x%05X..0x%05X" % (prev17, a))
                print("  0x%05X..0x%05X  %s:%s" % (a, e, dd, kk))
                prev17 = max(prev17, e)
            if prev17 < e0:
                print("       ---- free 0x%05X..0x%05X" % (prev17, e0))

    for name, items in (("EXT4", EXT4_PIECES), ("NTFS", NTFS_PIECES),
                        ("EXFAT", EXFAT_PIECES)):
        file0 = items[0][0]
        if file0 not in files:
            continue
        a0 = value(files["kstate.fi"], name + "_OFF")
        e0 = a0 + value(files["kstate.fi"], name + "_MAX")
        parts = []
        for file, k, n in items:
            if file not in files or k not in files[file]:
                errors.append("%s:%s is missing -- the %s map is stale"
                              % (file, k, name))
                continue
            a = a0 + value(files[file], k)
            if a < a0 or a + n > e0:
                errors.append(
                    "%s:%s 0x%X..0x%X lies OUTSIDE %s 0x%X..0x%X"
                    % (file, k, a, a + n, name, a0, e0))
            parts.append((a, a + n, file, k))
        parts.sort()
        for i in range(len(parts)):
            a1, e1, d1, k1 = parts[i]
            for j in range(i + 1, len(parts)):
                a2, e2, d2, k2 = parts[j]
                if a2 >= e1:
                    break
                errors.append(
                    "COLLISION IN %s: %s:%s 0x%X..0x%X overlaps "
                    "%s:%s 0x%X..0x%X"
                    % (name, d1, k1, a1, e1, d2, k2, a2, e2))
        if verbose:
            print("  ---- breakdown of %s ----" % name)
            prevx = a0
            for a, e, dd, kk in parts:
                if a > prevx:
                    print("       ---- free 0x%05X..0x%05X" % (prevx, a))
                print("  0x%05X..0x%05X  %s:%s" % (a, e, dd, kk))
                prevx = max(prevx, e)
            if prevx < e0:
                print("       ---- free 0x%05X..0x%05X" % (prevx, e0))

    if verbose:
        vor = 0
        for a, e, n, d, k in pieces:
            if a > vor:
                print("       ---- free 0x%05X..0x%05X (%d KiB)"
                      % (vor, a, (a - vor) // 1024))
            print("  0x%05X..0x%05X  %-12s %s:%s" % (a, e, n, d, k))
            vor = max(vor, e)
        if vor < kdata:
            print("       ---- free 0x%05X..0x%05X (%d KiB)"
                  % (vor, kdata, (kdata - vor) // 1024))

    mode_words = value(files["kstate.fi"], "MODE_WORDS")
    modes = {}
    # Mode words live in the words_*.fi modules next to modeadhoc.fi.
    words = sorted(f for _, _, names in os.walk(kdir) for f in names
                   if f.startswith("words_") and f.endswith(".fi"))
    for file in ["modeadhoc.fi", "kmain.fi"] + words:
        path = find_fi(kdir, file)
        if path is None:
            continue
        for k, roh in read_constants(path).items():
            if not k.startswith("M_") or k == "M_MODE":
                continue
            try:
                v = int(roh.split("//")[0].strip(), 0)
            except ValueError:
                continue
            modes.setdefault(v, {}).setdefault(k, []).append(file)
    for v in sorted(modes):
        if len(modes[v]) > 1:
            wer = ", ".join("%s (%s)" % (k, "+".join(dd))
                            for k, dd in sorted(modes[v].items()))
            errors.append("COLLISION: mode index %d has two names: %s"
                          % (v, wer))
        if v >= mode_words * 64:
            wer = ", ".join(sorted(modes[v]))
            errors.append(
                "%s: mode index %d lies beyond the vector (MODE_WORDS * 64 "
                "= %d) -- eine alte Maske?" % (wer, v, mode_words * 64))
    if verbose:
        print("  ---- mode vector, %d words of 64 bits ----" % mode_words)
        for w in range(mode_words):
            inside = sorted((v % 64, n)
                          for v in modes if v // 64 == w
                          for n in modes[v])
            if not inside:
                continue
            print("  word %-2d  %2d of 64 used, highest bit %d"
                  % (w, len(set(b for b, _ in inside)),
                     max(b for b, _ in inside)))
            for b, n in inside:
                print("     %3d = %d*64+%-2d  %s" % (w * 64 + b, w, b, n))
        empty = [w for w in range(mode_words)
                if not any(v // 64 == w for v in modes)]
        print("  free words: %s"
              % (", ".join(str(w) for w in empty) or "keins"))

    vectors = {}
    for path in all_fi(kdir):
        file = os.path.basename(path)
        for k, roh in read_constants(path).items():
            if not k.startswith("VEC_"):
                continue
            try:
                v = int(roh, 0)
            except ValueError:
                continue
            vectors.setdefault(v, {}).setdefault(k, []).append(file)
    vector_errors = []
    for v in sorted(vectors):
        if len(vectors[v]) > 1:
            wer = ", ".join("%s (%s)" % (k, "+".join(d))
                            for k, d in sorted(vectors[v].items()))
            vector_errors.append("COLLISION: vector %d has two names: %s"
                           % (v, wer))
    errors += vector_errors
    if verbose:
        print("  ---- vector table ----")
        for v in sorted(vectors):
            print("  %3d  %s" % (v, ", ".join(sorted(vectors[v]))))

    for f in errors:
        print("  " + f)
    print("%d regions in 0x%X bytes of kdata, %d vectors, "
          "%d mode names in %d words, %d collisions"
          % (len(pieces), kdata, len(vectors),
             sum(len(x) for x in modes.values()), mode_words, len(errors)))
    return 1 if errors else 0

if __name__ == "__main__":
    sys.exit(main())
