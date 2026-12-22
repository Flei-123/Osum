#ifndef LKPI_LINUX_IO_H
#define LKPI_LINUX_IO_H

#include <linux/kernel.h>
#include <linux/preempt.h>

extern unsigned long lkpi_fake_mmio_base;
u32 lkpi_fake_mmio_read(unsigned long offset);
void lkpi_fake_mmio_write(unsigned long offset, u32 value);

#define LKPI_FAKE_MMIO_SPAN 0x3000UL

static inline bool lkpi_is_fake_mmio(const volatile void __iomem *addr)
{
	return lkpi_fake_mmio_base && (unsigned long)addr - lkpi_fake_mmio_base < LKPI_FAKE_MMIO_SPAN;
}

static inline u32 readl(const volatile void __iomem *addr)
{
	if (lkpi_is_fake_mmio(addr))
		return lkpi_fake_mmio_read((unsigned long)addr - lkpi_fake_mmio_base);
	return *(const volatile u32 *)addr;
}

static inline void writel(u32 value, volatile void __iomem *addr)
{
	if (lkpi_is_fake_mmio(addr)) {
		lkpi_fake_mmio_write((unsigned long)addr - lkpi_fake_mmio_base, value);
		return;
	}
	*(volatile u32 *)addr = value;
}

static inline u8 readb(const volatile void __iomem *addr)
{
	if (lkpi_is_fake_mmio(addr))
		return readl((const volatile void __iomem *)((unsigned long)addr & ~3UL)) >> (((unsigned long)addr & 3UL) * 8);
	return *(const volatile u8 *)addr;
}

static inline u16 readw(const volatile void __iomem *addr)
{
	if (lkpi_is_fake_mmio(addr))
		return readl((const volatile void __iomem *)((unsigned long)addr & ~3UL)) >> (((unsigned long)addr & 2UL) * 8);
	return *(const volatile u16 *)addr;
}

static inline u64 readq(const volatile void __iomem *addr)
{
	if (lkpi_is_fake_mmio(addr))
		return readl(addr) | (u64)readl((const volatile void __iomem *)((unsigned long)addr + 4)) << 32;
	return *(const volatile u64 *)addr;
}

static inline void writeb(u8 value, volatile void __iomem *addr)
{
	if (lkpi_is_fake_mmio(addr)) {
		unsigned long shift = ((unsigned long)addr & 3UL) * 8;
		volatile void __iomem *word = (volatile void __iomem *)((unsigned long)addr & ~3UL);

		writel((readl(word) & ~(0xffU << shift)) | ((u32)value << shift), word);
		return;
	}
	*(volatile u8 *)addr = value;
}

static inline void writew(u16 value, volatile void __iomem *addr)
{
	if (lkpi_is_fake_mmio(addr)) {
		unsigned long shift = ((unsigned long)addr & 2UL) * 8;
		volatile void __iomem *word = (volatile void __iomem *)((unsigned long)addr & ~3UL);

		writel((readl(word) & ~(0xffffU << shift)) | ((u32)value << shift), word);
		return;
	}
	*(volatile u16 *)addr = value;
}

static inline u8 ioread8(const volatile void __iomem *addr) { return readb(addr); }
static inline u16 ioread16(const volatile void __iomem *addr) { return readw(addr); }
static inline u32 ioread32(const volatile void __iomem *addr) { return readl(addr); }
static inline u64 ioread64(const volatile void __iomem *addr) { return readq(addr); }
static inline void iowrite32(u32 value, volatile void __iomem *addr) { writel(value, addr); }
static inline void writeq(u64 value, volatile void __iomem *addr)
{
	if (lkpi_is_fake_mmio(addr)) {
		writel((u32)value, addr);
		writel((u32)(value >> 32), (volatile void __iomem *)((unsigned long)addr + 4));
		return;
	}
	*(volatile u64 *)addr = value;
}

static inline void outb(u8 value, u16 port)
{
	__asm__ volatile("outb %0, %1" : : "a"(value), "Nd"(port));
}

static inline void outw(u16 value, u16 port)
{
	__asm__ volatile("outw %0, %1" : : "a"(value), "Nd"(port));
}

static inline void outl(u32 value, u16 port)
{
	__asm__ volatile("outl %0, %1" : : "a"(value), "Nd"(port));
}

static inline u8 inb(u16 port)
{
	u8 value;
	__asm__ volatile("inb %1, %0" : "=a"(value) : "Nd"(port));
	return value;
}

static inline u16 inw(u16 port)
{
	u16 value;
	__asm__ volatile("inw %1, %0" : "=a"(value) : "Nd"(port));
	return value;
}

static inline u32 inl(u16 port)
{
	u32 value;
	__asm__ volatile("inl %1, %0" : "=a"(value) : "Nd"(port));
	return value;
}

struct resource {
	resource_size_t start;
	resource_size_t end;
	const char *name;
	unsigned long flags;
	unsigned long desc;
	struct resource *parent, *sibling, *child;
};

#define IORESOURCE_IO 0x00000100UL
#define IORESOURCE_MEM 0x00000200UL
#define IORESOURCE_PREFETCH 0x00002000UL
#define IORESOURCE_MEM_64 0x00100000UL
#ifndef IORESOURCE_IRQ
#define IORESOURCE_IRQ 0x00000400UL
#endif
#ifndef IORESOURCE_DMA
#define IORESOURCE_DMA 0x00000800UL
#endif
#define IORESOURCE_UNSET 0x20000000UL
#define DEFINE_RES(_start, _size, _flags) \
	(struct resource){ .start = (_start), .end = (_start) + (_size) - 1, .flags = (_flags) }
#define DEFINE_RES_MEM(_start, _size) DEFINE_RES((_start), (_size), IORESOURCE_MEM)
#define DEFINE_RES_IO(_start, _size) DEFINE_RES((_start), (_size), IORESOURCE_IO)
#define IORESOURCE_TYPE_BITS 0x00001f00UL
static inline resource_size_t resource_size(const struct resource *res) { return res->end - res->start + 1; }
static inline unsigned long resource_type(const struct resource *res) { return res->flags & IORESOURCE_TYPE_BITS; }
static inline bool resource_contains(const struct resource *r1, const struct resource *r2)
{
	if (resource_type(r1) != resource_type(r2))
		return false;
	if ((r1->flags & IORESOURCE_UNSET) || (r2->flags & IORESOURCE_UNSET))
		return false;
	return r1->start <= r2->start && r1->end >= r2->end;
}

extern struct resource ioport_resource;
extern struct resource iomem_resource;

#define MEMREMAP_WB (1 << 0)
#define MEMREMAP_WT (1 << 1)
#define MEMREMAP_WC (1 << 2)
void *memremap(resource_size_t offset, size_t size, unsigned long flags);
void memunmap(void *addr);
void __iomem *ioremap(resource_size_t phys, unsigned long size);
void __iomem *ioremap_wc(resource_size_t phys, unsigned long size);
void __iomem *ioremap_cache(resource_size_t phys, unsigned long size);
struct device;
void __iomem *devm_ioremap_wc(struct device *dev, resource_size_t offset, resource_size_t size);
#define ioremap_uc ioremap
/* PAT covers write-combining here, so no MTRR is ever programmed (Linux returns 0 the same way when pat_enabled()). */
int arch_phys_wc_add(unsigned long base, unsigned long size);
void arch_phys_wc_del(int handle);
int arch_phys_wc_index(int handle);
int arch_io_reserve_memtype_wc(resource_size_t start, resource_size_t size);
void arch_io_free_memtype_wc(resource_size_t start, resource_size_t size);
void iounmap(volatile void __iomem *addr);
struct resource *__request_region(struct resource *parent, resource_size_t start,
				  resource_size_t count, const char *name, int flags);
void __release_region(struct resource *parent, resource_size_t start,
		      resource_size_t count);
int release_resource(struct resource *old);
struct resource *devm_request_mem_region(struct device *dev, resource_size_t start, resource_size_t n, const char *name);

#define request_region(start, count, name) \
	__request_region(&ioport_resource, (start), (count), (name), 0)
#define release_region(start, count) \
	__release_region(&ioport_resource, (start), (count))

/* Resource descriptors (include/linux/ioport.h, 6.12). */
enum {
	IORES_DESC_NONE = 0,
	IORES_DESC_CRASH_KERNEL = 1,
	IORES_DESC_ACPI_TABLES = 2,
	IORES_DESC_ACPI_NV_STORAGE = 3,
	IORES_DESC_PERSISTENT_MEMORY = 4,
	IORES_DESC_PERSISTENT_MEMORY_LEGACY = 5,
	IORES_DESC_DEVICE_PRIVATE_MEMORY = 6,
	IORES_DESC_RESERVED = 7,
	IORES_DESC_SOFT_RESERVED = 8,
	IORES_DESC_CXL = 9,
};
#define IORESOURCE_ROM_ENABLE (1 << 0)
#define IORESOURCE_ROM_SHADOW (1 << 1)
/* The mapped windows are plain memory (the fake BAR above is only reached through readl/writel): block copies are byte moves. */
static inline void memcpy_toio(volatile void __iomem *dst, const void *src, size_t count)
{
	__builtin_memcpy((void *)(unsigned long)dst, src, count);
}

static inline void memcpy_fromio(void *dst, const volatile void __iomem *src, size_t count)
{
	__builtin_memcpy(dst, (const void *)(unsigned long)src, count);
}

static inline void memset_io(volatile void __iomem *dst, int c, size_t count)
{
	__builtin_memset((void *)(unsigned long)dst, c, count);
}

#endif
