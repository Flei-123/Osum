#ifndef OSUM_OSUM_IF_H
#define OSUM_OSUM_IF_H

#define OSUM_ABI 1ULL
#define OSUM_CTX_OFFSET 0xAA800ULL
#define OSUM_CTX_VENDOR 16
#define OSUM_CTX_DEVICE 24
#define OSUM_CTX_SUBSYSTEM 32
#define OSUM_CTX_CLASS 40
#define OSUM_CTX_PROGIF 48
#define OSUM_CTX_BDF 56
#define OSUM_CTX_BAR0_MAPPED 64
#define OSUM_CTX_IRQ 72
#define OSUM_CTX_PCI_INDEX 80
#define OSUM_CTX_BAR0_PHYS 88

#define OSUM_BAR_COUNT 6
#define OSUM_BAR_IO 1ULL
#define OSUM_BAR_PREFETCH 2ULL
#define OSUM_BAR_64BIT 4ULL

#define OSUM_KERNEL_SYMBOLS \
	k_abi k_puts \
	k_pcicfg_read k_pcicfg_write k_pcibar \
	k_ioremap k_frames k_frames_free k_fwreq \
	k_panel_attach k_panel_detach \
	k_wifi_register k_wifi_unregister k_wifi_hw k_clock_ns k_mmio_fake k_mmio_rd k_mmio_wr \
	k_gc_gem_create k_gc_gem_close k_gc_gem_mmap_offset k_gc_register k_gc_unregister k_gc_job_cmd k_gc_va_ptr \
	k_ioremap_attr k_platcfg_read k_drm_files_register k_drm_files_unregister k_drm_uaccess k_drm_fd \
	k_display_claim k_display_release k_vmap k_vunmap k_cursor_attach k_cursor_detach k_gpu_opregion

unsigned long long k_abi(void);
void k_puts(const char *text);
unsigned long long k_pcicfg_read(unsigned long long offset);
void k_pcicfg_write(unsigned long long offset, unsigned long long value);
/* Read-only config space of a chipset function on bus 0 (host bridge 00.0, ISA bridge 1f.0); all ones for anything else. */
unsigned long long k_platcfg_read(unsigned long long devfn, unsigned long long offset);
/* Copy of a firmware table the bound Intel GPU names (ACPI OpRegion at ASLS, or its RVDA VBT); 0 = not such a table. */
unsigned long long k_gpu_opregion(unsigned long long phys, unsigned long long size, void *dst);
unsigned long long k_pcibar(unsigned long long index, unsigned long long *out);
unsigned long long k_ioremap(unsigned long long phys, unsigned long long size);
/* Cache attribute of k_ioremap_attr (kernel arch/x86_64/pat.fi). WC/WB fall back to UC when the CPU's PAT has no such entry. */
#define OSUM_IOREMAP_UC 0ULL
#define OSUM_IOREMAP_WC 1ULL
#define OSUM_IOREMAP_WB 2ULL
unsigned long long k_ioremap_attr(unsigned long long phys, unsigned long long size, unsigned long long attr);
unsigned long long k_frames(unsigned long long count);
void k_frames_free(unsigned long long addr, unsigned long long count);
/* Scattered pages of k_frames runs as one range of addresses; attr as for k_ioremap_attr. 0 = refused or no room. */
unsigned long long k_vmap(const unsigned long long *frames, unsigned long long count, unsigned long long attr);
unsigned long long k_vunmap(unsigned long long addr);
unsigned long long k_clock_ns(void);
unsigned long long k_mmio_fake(void);
unsigned long long k_mmio_rd(unsigned long long offset);
unsigned long long k_mmio_wr(unsigned long long offset, unsigned long long value);
unsigned long long k_fwreq(const char *name, const unsigned char *hash, unsigned long long dst, unsigned long long cap);

/* Everything the kernel draws goes to this linear XRGB8888 memory from now on, until the detach. `base` is a write-combined
 * address of this module, and the module held a display claim before it set the mode. 0 = refused. */
unsigned long long k_panel_attach(unsigned long long base, unsigned long long width, unsigned long long height,
				  unsigned long long pitch);
unsigned long long k_panel_detach(void);
/* The hardware pointer: `pixels` is a mapped OSUM_CURSOR_SIDE square of premultiplied ARGB8888 without row padding that the kernel
 * draws into, `place` a void (*)(x, y, visible) that moves the plane (x and y are signed). The kernel calls it from any core with
 * interrupts off. 1 on success; after k_cursor_detach no call is running or follows. */
#define OSUM_CURSOR_SIDE 64
unsigned long long k_cursor_attach(unsigned long long pixels, unsigned long long place);
unsigned long long k_cursor_detach(void);
/* A driver is about to program the display pipes: 1 when the kernel's native driver let go of them, 0 when it cannot. */
unsigned long long k_display_claim(unsigned long long state, const char *driver);
unsigned long long k_display_release(void);

/* Generic GPU core (kernel/gfx/drm/gpucore/gcbridge.fi). The gem calls return 0 or a POSITIVE errno; the handle and id
 * outputs are 64-bit words the kernel writes through the given addresses. */
unsigned long long k_gc_gem_create(unsigned long long core, unsigned long long client, unsigned long long size,
				   unsigned long long placement, unsigned long long *handle, unsigned long long *id);
unsigned long long k_gc_gem_close(unsigned long long core, unsigned long long client, unsigned long long handle);
unsigned long long k_gc_gem_mmap_offset(unsigned long long client, unsigned long long handle, unsigned long long *offset);

/* A DRM driver module as backend of the core: "run" executes one job (status as gcuapi.STATUS_*), "reset" is called
 * when the scheduler times a job out. Both are C functions the kernel calls with (state, argument). */
struct osum_gc_backend {
	unsigned long long run;
	unsigned long long reset;
	unsigned long long vendor;
	unsigned long long device;
	unsigned long long va_bits;
	unsigned long long engines;
	unsigned long long tag;
};

unsigned long long k_gc_register(const struct osum_gc_backend *backend);
void k_gc_unregister(unsigned long long tag);

/* Job window for a backend's "run" hook: the command buffer of the job (GPU virtual address, dword count; 0 or a positive
 * errno) and a kernel pointer for a GPU virtual address of the job's VM (0 = unbound = GPU page fault). */
unsigned long long k_gc_job_cmd(unsigned long long core, unsigned long long job, unsigned long long *cmd_va,
				unsigned long long *cmd_dwords);
unsigned long long k_gc_va_ptr(unsigned long long core, unsigned long long job, unsigned long long va);

/*
 * A DRM driver module that serves /dev/dri itself (kernel/gfx/drm/modfile): every open file, dma-buf, syncobj and sync file of
 * the driver is a struct file of the module, the kernel holds one reference per descriptor and calls back through "op".
 * op(code, file, a, b, c) returns a value or a negative errno.
 */
#define OSUM_DRMF_OPEN 1ULL    /* a = 1 for the render node; returns the struct file */
#define OSUM_DRMF_RELEASE 2ULL
#define OSUM_DRMF_IOCTL 3ULL   /* a = command, b = user argument, c = ns slept since the last attempt; -ERESTARTSYS: sleep, call again */
#define OSUM_DRMF_MMAP 4ULL    /* a = offset, b = bytes, c = struct osum_drm_map */
#define OSUM_DRMF_READ 5ULL    /* a = user buffer, b = bytes */
#define OSUM_DRMF_POLL 6ULL
#define OSUM_DRMF_UNMAP 7ULL   /* file = the cookie of an OSUM_DRM_MAP_PAGES answer */
#define OSUM_DRMF_SEEK 8ULL    /* a = offset, b = whence; returns the position */
#define OSUM_DRMF_LOAD 9ULL    /* no file; a = struct osum_gpu_load */
#define OSUM_DRMF_TICK 10ULL   /* no file; only runs what is due: timers, work, polled interrupts */
#define OSUM_DRMF_HEAP 11ULL   /* no file; returns the bytes the module's heap holds */

/* What the engines did since the driver started. Classes: render, copy, video, video enhance (enum drm_i915_gem_engine_class). */
#define OSUM_GPU_CLASSES 4
struct osum_gpu_load {
	unsigned long long device; /* PCI device id */
	unsigned long long now_ns;
	unsigned long long busy_ns[OSUM_GPU_CLASSES]; /* mean of the engines of a class */
};

struct osum_drm_files {
	unsigned long long op;
	unsigned long long tag;
};

#define OSUM_DRM_MAP_CORE 1ULL  /* a buffer of the generic core: value = its mmap offset */
/* Pages of the driver: value = list of `pages` physical addresses, attr = OSUM_IOREMAP_*. The list and the pages stay valid
 * until OSUM_DRMF_UNMAP. 2 was one contiguous run; a module or kernel of that time must not take one for the other. */
#define OSUM_DRM_MAP_PAGES 3ULL
struct osum_drm_map {
	unsigned long long kind;
	unsigned long long value;
	unsigned long long pages;
	unsigned long long cookie;
	unsigned long long attr;
};

/* 1 on success, 0 when refused (the generic core has a driver backend, or another module serves the nodes). */
unsigned long long k_drm_files_register(const struct osum_drm_files *ops);
void k_drm_files_unregister(unsigned long long tag);
/* 0 copied, 1 fault, 2 no system call is being served. */
unsigned long long k_drm_uaccess(unsigned long long to, unsigned long long from, unsigned long long n, unsigned long long to_user);
#define OSUM_DRM_FD_IN_USER 0ULL
#define OSUM_DRM_FD_RESERVE 1ULL /* a = open flags; returns a descriptor */
#define OSUM_DRM_FD_BIND 2ULL    /* a = descriptor, b = struct file */
#define OSUM_DRM_FD_DROP 3ULL    /* a = reserved descriptor */
#define OSUM_DRM_FD_TOKEN 4ULL   /* a = descriptor; returns the struct file or 0 */
#define OSUM_DRM_FD_SHM_PIN 5ULL   /* a = shared-memory descriptor; returns a cookie or -errno */
#define OSUM_DRM_FD_SHM_PAGES 6ULL /* a = cookie; returns the page count */
#define OSUM_DRM_FD_SHM_FRAME 7ULL /* a = cookie, b = page; returns its physical address or 0 */
#define OSUM_DRM_FD_SHM_UNPIN 8ULL /* a = cookie; needs no process */
unsigned long long k_drm_fd(unsigned long long op, unsigned long long a, unsigned long long b);

#define OSUM_WIFI_HW_RESET 1ULL
#define OSUM_WIFI_HW_TX 2ULL
#define OSUM_WIFI_HW_RESP 3ULL
#define OSUM_WIFI_HW_NETS 4ULL
#define OSUM_WIFI_HW_BEACON 5ULL

struct osum_wifi_ops {
	unsigned long long ready;
	unsigned long long tx;
	unsigned long long rx_take;
	unsigned long long set_channel;
	unsigned long long op;
	unsigned long long bssid_set;
	unsigned long long addr_set;
	unsigned long long aid_set;
	unsigned long long scan_state;
	unsigned long long rssi;
	unsigned long long key_data;
	unsigned long long rx_decrypted;
	unsigned long long tag;
	unsigned long long perm_addr; /* appended after tag; announced by the tag value */
};

unsigned long long k_wifi_register(const struct osum_wifi_ops *ops);
void k_wifi_unregister(unsigned long long tag);
unsigned long long k_wifi_hw(unsigned long long op, unsigned long long a, unsigned long long b,
			     unsigned long long c);

static inline unsigned long long osum_ctx_read(unsigned long long state,
					       unsigned long long offset)
{
	return *(volatile unsigned long long *)(state + OSUM_CTX_OFFSET + offset);
}

#endif
