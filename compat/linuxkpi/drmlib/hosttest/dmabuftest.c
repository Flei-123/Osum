// SPDX-License-Identifier: GPL-2.0-only
// Tests for drmrt/dmabuf.c: export, fd round-trip, attach/detach, map/unmap, cpu_access and release on last put.
#include <linux/device.h>
#include <linux/dma-buf.h>
#include <linux/scatterlist.h>
#include "drmtest.h"

static int db_attached, db_mapped, db_cpu_depth, db_released;
static struct sg_table db_dummy_sgt;

static int test_db_attach(struct dma_buf *db, struct dma_buf_attachment *att)
{
	(void)db; (void)att;
	db_attached++;
	return 0;
}

static void test_db_detach(struct dma_buf *db, struct dma_buf_attachment *att)
{
	(void)db; (void)att;
	db_attached--;
}

static struct sg_table *test_db_map(struct dma_buf_attachment *att, enum dma_data_direction dir)
{
	(void)att; (void)dir;
	db_mapped++;
	return &db_dummy_sgt;
}

static void test_db_unmap(struct dma_buf_attachment *att, struct sg_table *sgt, enum dma_data_direction dir)
{
	(void)att; (void)sgt; (void)dir;
	db_mapped--;
}

static int test_db_begin_cpu(struct dma_buf *db, enum dma_data_direction dir)
{
	(void)db; (void)dir;
	db_cpu_depth++;
	return 0;
}

static int test_db_end_cpu(struct dma_buf *db, enum dma_data_direction dir)
{
	(void)db; (void)dir;
	db_cpu_depth--;
	return 0;
}

static void test_db_release(struct dma_buf *db)
{
	(void)db;
	db_released++;
}

static const struct dma_buf_ops test_db_ops = {
	.attach = test_db_attach,
	.detach = test_db_detach,
	.map_dma_buf = test_db_map,
	.unmap_dma_buf = test_db_unmap,
	.begin_cpu_access = test_db_begin_cpu,
	.end_cpu_access = test_db_end_cpu,
	.release = test_db_release,
};

void test_dmabuf(void)
{
	struct dma_buf_export_info info = {
		.exp_name = "test",
		.ops = &test_db_ops,
		.size = 4096,
		.flags = O_RDWR,
	};
	struct device dev = { 0 };
	struct dma_buf *db, *db2;
	struct dma_buf_attachment *att;
	struct sg_table *sgt;
	int fd;

	db_attached = db_mapped = db_cpu_depth = db_released = 0;
	db = dma_buf_export(&info);
	drmtest_check(!IS_ERR(db) && db->resv != NULL, "dma_buf_export creates buffer with default dma_resv");
	att = dma_buf_attach(db, &dev);
	drmtest_check(!IS_ERR(att) && db_attached == 1, "dma_buf_attach invokes ops->attach");
	sgt = dma_buf_map_attachment(att, DMA_BIDIRECTIONAL);
	drmtest_check(sgt == &db_dummy_sgt && db_mapped == 1, "dma_buf_map_attachment invokes ops->map_dma_buf");
	dma_buf_unmap_attachment(att, sgt, DMA_BIDIRECTIONAL);
	drmtest_check(db_mapped == 0, "dma_buf_unmap_attachment invokes ops->unmap_dma_buf");
	dma_buf_detach(db, att);
	drmtest_check(db_attached == 0, "dma_buf_detach invokes ops->detach");
	drmtest_check(dma_buf_begin_cpu_access(db, DMA_FROM_DEVICE) == 0 && db_cpu_depth == 1, "begin_cpu_access calls op");
	drmtest_check(dma_buf_end_cpu_access(db, DMA_FROM_DEVICE) == 0 && db_cpu_depth == 0, "end_cpu_access calls op");
	fd = dma_buf_fd(db, 0);
	drmtest_check(fd >= 3, "dma_buf_fd installs fd");
	db2 = dma_buf_get(fd);
	drmtest_check(db2 == db, "dma_buf_get resolves fd back to dma_buf");
	dma_buf_put(db2);
	drmtest_check(db_released == 0, "buffer stays alive while fd holds a ref");
	dma_buf_put(db);
	drmtest_check(db_released == 1, "last dma_buf_put invokes ops->release");
}
