/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_SPI_SPI_H
#define LKPI_LINUX_SPI_SPI_H
#include <linux/device.h>
#include <linux/list.h>
#include <linux/types.h>
struct spi_controller;
struct spi_device {
	struct device dev;
	struct spi_controller *controller;
	u32 max_speed_hz;
	u8 chip_select;
	u8 bits_per_word;
	u32 mode;
};
struct spi_transfer {
	const void *tx_buf;
	void *rx_buf;
	unsigned int len;
	u32 speed_hz;
	u8 bits_per_word;
	struct list_head transfer_list;
};
struct spi_message {
	struct list_head transfers;
	struct spi_device *spi;
	int status;
	unsigned int actual_length;
};
static inline void spi_message_init(struct spi_message *m) { INIT_LIST_HEAD(&m->transfers); m->spi = NULL; m->status = 0; m->actual_length = 0; }
static inline void spi_message_add_tail(struct spi_transfer *t, struct spi_message *m) { list_add_tail(&t->transfer_list, &m->transfers); }
static inline void spi_message_init_with_transfers(struct spi_message *m, struct spi_transfer *xfers, unsigned int num_xfers)
{
	unsigned int i;

	spi_message_init(m);
	for (i = 0; i < num_xfers; i++)
		spi_message_add_tail(&xfers[i], m);
}
int spi_sync(struct spi_device *spi, struct spi_message *message);
int spi_setup(struct spi_device *spi);
#endif
