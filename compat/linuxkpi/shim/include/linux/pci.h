#ifndef LKPI_LINUX_PCI_H
#define LKPI_LINUX_PCI_H

#include <linux/kernel.h>
#include <linux/io.h>
#include <linux/module.h>
#include <linux/device.h>
#include <linux/dma-mapping.h>
#include <linux/mod_devicetable.h>
#include <linux/interrupt.h>

#define PCI_SUBVENDOR_ID_REDHAT_QUMRANET 0x1af4
#define PCI_SUBDEVICE_ID_QEMU 0x1100
#define PCI_NUM_RESOURCES 6
#define PCI_BASE_ADDRESS_0 0x10
#define PCIE_LINK_STATE_L0S 1
#define PCIE_LINK_STATE_L1 2
#define PCIE_LINK_STATE_CLKPM 4
struct pci_dev;
int pci_disable_link_state(struct pci_dev *pdev, int state);
#define PCI_BASE_ADDRESS_MEM_TYPE_MASK 0x06
#define PCI_BASE_ADDRESS_MEM_TYPE_64 0x04
#define PCI_BASE_ADDRESS_MEM_MASK (~0x0fUL)
typedef int pci_power_t;
#define PCI_D0 0
#define PCI_D1 1
#define PCI_D2 2
#define PCI_D3hot 3
#define PCI_D3cold 4
#define PCI_EXP_LNKCTL 16
#define PCI_EXP_LNKCTL_ASPM_L0S 0x0001
#define PCI_EXP_LNKCTL_ASPM_L1 0x0002
#define PCI_EXP_LNKCTL_ASPMC 0x0003
#define PCI_EXP_LNKSTA 18
#define PCI_EXP_LNKSTA_CLS 0x000f
#define PCI_EXP_LNKSTA_CLS_2_5GB 0x0001
#define PCI_EXP_LNKSTA_CLS_5_0GB 0x0002
#define PCI_EXP_LNKSTA_CLS_8_0GB 0x0003
#define PCI_EXP_DEVCTL2 40
#define PCI_EXP_DEVCTL2_LTR_EN 0x0400
#define PCI_VENDOR_ID_INTEL 0x8086
#define PCI_VENDOR_ID_REALTEK 0x10ec
#define PCI_VENDOR_ID_ASMEDIA 0x1b21
#define PCI_EXP_LNKCTL_CLKREQ_EN 0x0100
#define PCI_EXT_CAP_ID_L1SS 0x1e
#define PCI_L1SS_CTL1 0x08
#define PCI_L1SS_CTL1_L1SS_MASK 0x0000000f
#define PCI_IRQ_INTX 0x01
#define PCI_IRQ_MSI 0x02
#define PCI_ERR_ROOT_COMMAND 0x2c
#define PCI_ERR_ROOT_STATUS 0x30
#define PCI_ERR_ROOT_ERR_SRC 0x34
#define PCI_EXT_CAP_ID_ERR 0x01
#define PCI_COMMAND 4
#define PCI_COMMAND_INTX_DISABLE 0x400
#define PCI_STATUS 6
#define PCI_STATUS_INTERRUPT 0x08
struct msix_entry { u32 vector; u16 entry; };

struct pci_bus { struct pci_bus *parent; unsigned char number; struct pci_dev *self; };
struct pci_dev {
	struct device dev;
	unsigned int bridge_d3:1;
	resource_size_t rom;
	size_t romlen;
	struct pci_bus *bus;
	u16 vendor;
	u16 device;
	u16 subsystem_vendor;
	u16 subsystem_device;
	u32 class;
	u8 revision;
	unsigned int msi_enabled:1;
	unsigned int msix_enabled:1;
	u16 msi_cap;
	u16 msix_cap;
	u32 saved_config_space[16];
	u8 irq;
	u32 devfn;
	u32 requested;
	struct resource resource[PCI_NUM_RESOURCES];
};

struct pci_driver {
	const char *name;
	const struct pci_device_id *id_table;
	int (*probe)(struct pci_dev *dev, const struct pci_device_id *id);
	void (*remove)(struct pci_dev *dev);
	void (*shutdown)(struct pci_dev *dev);
	const struct pci_error_handlers *err_handler;
	const struct attribute_group **groups;
	const struct attribute_group **dev_groups;
	struct device_driver driver;
};

#define to_pci_dev(d) container_of(d, struct pci_dev, dev)
#define pci_resource_start(dev, bar) ((dev)->resource[(bar)].start)
#define pci_resource_flags(dev, bar) ((dev)->resource[(bar)].flags)
#define pci_resource_len(dev, bar) \
	((dev)->resource[(bar)].flags ? \
	 (dev)->resource[(bar)].end - (dev)->resource[(bar)].start + 1 : 0)
#define module_pci_driver(drv) \
	int drv##_init(void) { return pci_register_driver(&drv); } \
	void drv##_exit(void) { pci_unregister_driver(&drv); } \
	module_init(drv##_init); \
	module_exit(drv##_exit)
#define pci_register_driver(driver) __pci_register_driver((driver), THIS_MODULE, #driver)

int __pci_register_driver(struct pci_driver *driver, struct module *owner, const char *name);
void pci_unregister_driver(struct pci_driver *driver);
int pcim_enable_device(struct pci_dev *dev);
int pci_request_region(struct pci_dev *dev, int bar, const char *name);
void pci_release_regions(struct pci_dev *dev);

int pci_read_config_dword(struct pci_dev *dev, int where, u32 *val);
int pci_read_config_word(struct pci_dev *dev, int where, u16 *val);
int pci_read_config_byte(struct pci_dev *dev, int where, u8 *val);
int pci_enable_device(struct pci_dev *dev);
void pci_disable_device(struct pci_dev *dev);
int pci_request_regions(struct pci_dev *dev, const char *name);
void __iomem *pci_iomap(struct pci_dev *dev, int bar, unsigned long max_len);
void pci_iounmap(struct pci_dev *dev, void __iomem *addr);
int pci_alloc_irq_vectors(struct pci_dev *dev, unsigned int min_vecs, unsigned int max_vecs, unsigned int flags);
void pci_free_irq_vectors(struct pci_dev *dev);
struct pci_dev *pci_upstream_bridge(struct pci_dev *dev);
int pci_write_config_word(struct pci_dev *dev, int where, u16 val);
int pci_write_config_byte(struct pci_dev *dev, int where, u8 val);
void pci_set_master(struct pci_dev *dev);
u16 pci_find_ext_capability(struct pci_dev *dev, int cap_id);
int pcie_capability_read_word(struct pci_dev *dev, int pos, u16 *val);
struct pci_dev *pcie_find_root_port(struct pci_dev *dev);
struct pci_dev *pci_dev_get(struct pci_dev *dev);
void pci_dev_put(struct pci_dev *dev);
const char *pci_name(const struct pci_dev *dev);
bool pci_pme_capable(struct pci_dev *dev, pci_power_t state);
int pci_enable_msi(struct pci_dev *dev);
int pci_enable_msix_range(struct pci_dev *dev, struct msix_entry *entries, int minvec, int maxvec);
int pci_assign_resource(struct pci_dev *dev, int resno);
void pci_lock_rescan_remove(void);
void pci_unlock_rescan_remove(void);
int pci_rescan_bus(struct pci_bus *bus);
void pci_stop_and_remove_bus_device(struct pci_dev *dev);
int pcim_iomap_regions_request_all(struct pci_dev *dev, int mask, const char *name);
void __iomem *const *pcim_iomap_table(struct pci_dev *dev);
void pci_clear_master(struct pci_dev *dev);
int pci_write_config_dword(struct pci_dev *dev, int where, u32 val);
u8 pci_find_capability(struct pci_dev *dev, int cap_id);
int pci_irq_vector(struct pci_dev *dev, unsigned int nr);
struct pci_saved_state;
int pci_save_state(struct pci_dev *dev);
void pci_restore_state(struct pci_dev *dev);
struct pci_saved_state *pci_store_saved_state(struct pci_dev *dev);
int pci_load_saved_state(struct pci_dev *dev, struct pci_saved_state *state);
int pci_set_power_state(struct pci_dev *dev, pci_power_t state);
int pci_wake_from_d3(struct pci_dev *dev, bool enable);
bool pci_device_is_present(struct pci_dev *dev);
bool pci_wait_for_pending_transaction(struct pci_dev *dev);
int pci_reset_function(struct pci_dev *dev);
bool pci_pr3_present(struct pci_dev *dev);
void __iomem *pci_map_rom(struct pci_dev *pdev, size_t *size);
void pci_unmap_rom(struct pci_dev *pdev, void __iomem *rom);
struct pci_dev *pci_get_domain_bus_and_slot(int domain, unsigned int bus, unsigned int devfn);
struct pci_dev *pci_get_base_class(unsigned int class, struct pci_dev *from);
#define PCI_DEVFN(slot, func) ((((slot) & 0x1f) << 3) | ((func) & 0x07))
#define PCI_DEVID(bus, devfn) ((((u16)(bus)) << 8) | (devfn))
#define PCI_SLOT(devfn) (((devfn) >> 3) & 0x1f)
#define PCI_FUNC(devfn) ((devfn) & 0x07)
#define PCI_ERROR_RESPONSE (~0ULL)
#define PCI_POSSIBLE_ERROR(val) ((val) == ((typeof(val))PCI_ERROR_RESPONSE))
/* One PCI segment; the bound function is never surprise-removed (drvctl remove unbinds first). */
static inline int pci_domain_nr(struct pci_bus *bus) { (void)bus; return 0; }
static inline bool pci_is_root_bus(struct pci_bus *pbus) { return !pbus->parent; }
static inline bool pci_dev_is_disconnected(const struct pci_dev *dev) { (void)dev; return false; }
/* No PCIe hotplug driver that could act on the device. */
static inline void pci_ignore_hotplug(struct pci_dev *dev) { (void)dev; }
static inline int pci_rebar_bytes_to_size(u64 bytes)
{
	bytes = roundup_pow_of_two(bytes);
	return (ilog2(bytes) > 20 ? ilog2(bytes) : 20) - 20;
}
static inline void pci_set_drvdata(struct pci_dev *dev, void *data)
{
	dev->dev.driver_data = data;
}

static inline void *pci_get_drvdata(struct pci_dev *dev)
{
	return dev->dev.driver_data;
}

/* PCI error recovery (AER) types of the Linux ABI: drivers declare handlers, no AER core calls them here. */
typedef unsigned int pci_channel_state_t;
#define pci_channel_io_normal ((pci_channel_state_t)1)
#define pci_channel_io_frozen ((pci_channel_state_t)2)
#define pci_channel_io_perm_failure ((pci_channel_state_t)3)
typedef unsigned int pci_ers_result_t;
#define PCI_ERS_RESULT_NONE ((pci_ers_result_t)1)
#define PCI_ERS_RESULT_CAN_RECOVER ((pci_ers_result_t)2)
#define PCI_ERS_RESULT_NEED_RESET ((pci_ers_result_t)3)
#define PCI_ERS_RESULT_DISCONNECT ((pci_ers_result_t)4)
#define PCI_ERS_RESULT_RECOVERED ((pci_ers_result_t)5)
#define PCI_ERS_RESULT_NO_AER_DRIVER ((pci_ers_result_t)6)
struct pci_dev;
struct pci_error_handlers {
	pci_ers_result_t (*error_detected)(struct pci_dev *dev,
					   pci_channel_state_t error);
	pci_ers_result_t (*mmio_enabled)(struct pci_dev *dev);
	pci_ers_result_t (*slot_reset)(struct pci_dev *dev);
	void (*reset_prepare)(struct pci_dev *dev);
	void (*reset_done)(struct pci_dev *dev);
	void (*resume)(struct pci_dev *dev);
	void (*cor_error_detected)(struct pci_dev *dev);
};
#if __has_include(<linux/pci_regs.h>)
#include <linux/pci_regs.h>
#endif
#ifndef PCI_VENDOR_ID_APPLE
#define PCI_VENDOR_ID_APPLE 0x106b
#endif
#ifndef PCI_STD_RESOURCES
#define PCI_STD_RESOURCES 0
#endif
#ifndef PCI_CLASS_BRIDGE_ISA
#define PCI_CLASS_BRIDGE_ISA 0x0601
#endif
#ifndef PCI_CLASS_ACCELERATOR_PROCESSING
#define PCI_CLASS_ACCELERATOR_PROCESSING 0x1200
#endif
#ifndef PCIBIOS_MIN_MEM
#define PCIBIOS_MIN_MEM 0x10000000UL
#endif
#ifndef PCI_IRQ_MSIX
#define PCI_IRQ_MSIX 0x04
#endif
#ifndef PCI_IRQ_ALL_TYPES
#define PCI_IRQ_ALL_TYPES (PCI_IRQ_INTX | PCI_IRQ_MSI | PCI_IRQ_MSIX)
#endif
#ifndef PCI_STD_RESOURCE_END
#define PCI_STD_RESOURCE_END 5
#endif
resource_size_t pcibios_align_resource(void *data, const struct resource *res, resource_size_t size, resource_size_t align);
#ifndef PCI_CLASS_DISPLAY_VGA
#define PCI_CLASS_DISPLAY_VGA 0x0300
#endif
#ifndef PCI_BASE_CLASS_DISPLAY
#define PCI_BASE_CLASS_DISPLAY 0x03
#endif
#ifndef PCI_VENDOR_ID_ATI
#define PCI_VENDOR_ID_ATI 0x1002
#endif
#ifndef PCI_VENDOR_ID_AMD
#define PCI_VENDOR_ID_AMD 0x1022
#endif
#ifndef PCI_CLASS_DISPLAY_OTHER
#define PCI_CLASS_DISPLAY_OTHER 0x0380
#endif
#ifndef PCI_VENDOR_ID_DELL
#define PCI_VENDOR_ID_DELL 0x1028
#endif
#ifndef PCI_BRIDGE_RESOURCE_NUM
#define PCI_BRIDGE_RESOURCE_NUM 4
#endif
struct resource *pci_bus_resource_n(const struct pci_bus *bus, int n);
int pci_bus_read_config_byte(struct pci_bus *bus, unsigned int devfn, int where, u8 *val);
int pci_bus_read_config_word(struct pci_bus *bus, unsigned int devfn, int where, u16 *val);
int pci_bus_write_config_byte(struct pci_bus *bus, unsigned int devfn, int where, u8 val);
void __iomem *pci_iomap_range(struct pci_dev *dev, int bar, unsigned long offset, unsigned long max_len);
void pci_disable_msi(struct pci_dev *dev);
void pci_d3cold_disable(struct pci_dev *dev);
void pci_d3cold_enable(struct pci_dev *dev);
const struct pci_device_id *pci_match_id(const struct pci_device_id *ids, struct pci_dev *dev);
int pci_dev_present(const struct pci_device_id *ids);
struct pci_dev *pci_get_class(unsigned int class, struct pci_dev *from);
u32 pci_rebar_get_possible_sizes(struct pci_dev *pdev, int bar);
int pci_resize_resource(struct pci_dev *dev, int resno, int size, int exclude_bars);
void pci_release_resource(struct pci_dev *dev, int resno);
int pci_bus_alloc_resource(struct pci_bus *bus, struct resource *res, resource_size_t size, resource_size_t align,
			   resource_size_t min, unsigned long type_mask,
			   resource_size_t (*alignf)(void *, const struct resource *, resource_size_t, resource_size_t),
			   void *alignf_data);
void pci_assign_unassigned_bus_resources(struct pci_bus *bus);
resource_size_t pcibios_align_resource(void *data, const struct resource *res, resource_size_t size, resource_size_t align);
#define __pci_bus_for_each_res0(bus, res, ...) \
	for (unsigned int __b = 0; (res = pci_bus_resource_n(bus, __b)) || __b < PCI_BRIDGE_RESOURCE_NUM; __b++)
#define __pci_bus_for_each_res1(bus, res, __b) \
	for (__b = 0; (res = pci_bus_resource_n(bus, __b)) || __b < PCI_BRIDGE_RESOURCE_NUM; __b++)
/* Picks the variant by the number of extra arguments: none -> res0, one index variable -> res1. */
#define __pci_res_pick(unused, index, name, ...) name
#define pci_bus_for_each_resource(bus, res, ...) \
	__pci_res_pick(unused, ##__VA_ARGS__, __pci_bus_for_each_res1, __pci_bus_for_each_res0)(bus, res, ##__VA_ARGS__)
#ifndef PCI_ROM_RESOURCE
#define PCI_ROM_RESOURCE 6
#endif
enum pci_bus_speed {
	PCI_SPEED_33MHz			= 0x00,
	PCI_SPEED_66MHz			= 0x01,
	PCI_SPEED_66MHz_PCIX		= 0x02,
	PCI_SPEED_100MHz_PCIX		= 0x03,
	PCI_SPEED_133MHz_PCIX		= 0x04,
	PCI_SPEED_66MHz_PCIX_ECC	= 0x05,
	PCI_SPEED_100MHz_PCIX_ECC	= 0x06,
	PCI_SPEED_133MHz_PCIX_ECC	= 0x07,
	PCI_SPEED_66MHz_PCIX_266	= 0x09,
	PCI_SPEED_100MHz_PCIX_266	= 0x0a,
	PCI_SPEED_133MHz_PCIX_266	= 0x0b,
	AGP_UNKNOWN			= 0x0c,
	AGP_1X				= 0x0d,
	AGP_2X				= 0x0e,
	AGP_4X				= 0x0f,
	AGP_8X				= 0x10,
	PCI_SPEED_66MHz_PCIX_533	= 0x11,
	PCI_SPEED_100MHz_PCIX_533	= 0x12,
	PCI_SPEED_133MHz_PCIX_533	= 0x13,
	PCIE_SPEED_2_5GT		= 0x14,
	PCIE_SPEED_5_0GT		= 0x15,
	PCIE_SPEED_8_0GT		= 0x16,
	PCIE_SPEED_16_0GT		= 0x17,
	PCIE_SPEED_32_0GT		= 0x18,
	PCIE_SPEED_64_0GT		= 0x19,
	PCI_SPEED_UNKNOWN		= 0xff,
};
enum pcie_link_width {
	PCIE_LNK_WIDTH_RESRV	= 0x00,
	PCIE_LNK_X1		= 0x01,
	PCIE_LNK_X2		= 0x02,
	PCIE_LNK_X4		= 0x04,
	PCIE_LNK_X8		= 0x08,
	PCIE_LNK_X12		= 0x0c,
	PCIE_LNK_X16		= 0x10,
	PCIE_LNK_X32		= 0x20,
	PCIE_LNK_WIDTH_UNKNOWN	= 0xff,
};
enum pci_bus_speed pcie_get_speed_cap(struct pci_dev *dev);
enum pcie_link_width pcie_get_width_cap(struct pci_dev *dev);
u32 pcie_bandwidth_available(struct pci_dev *dev, struct pci_dev **limiting_dev, enum pci_bus_speed *speed,
			     enum pcie_link_width *width);
bool pcie_aspm_enabled(struct pci_dev *pdev);
int pci_enable_atomic_ops_to_root(struct pci_dev *dev, u32 cap_mask);
#endif
