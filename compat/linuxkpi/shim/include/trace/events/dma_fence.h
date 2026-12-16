/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_TRACE_EVENTS_DMA_FENCE_H
#define LKPI_TRACE_EVENTS_DMA_FENCE_H
/* Tracepoints compiled out, as with CONFIG_TRACEPOINTS off. */
#define trace_dma_fence_init(fence) do { } while (0)
#define trace_dma_fence_emit(fence) do { } while (0)
#define trace_dma_fence_destroy(fence) do { } while (0)
#define trace_dma_fence_enable_signal(fence) do { } while (0)
#define trace_dma_fence_signaled(fence) do { } while (0)
#define trace_dma_fence_wait_start(fence) do { } while (0)
#define trace_dma_fence_wait_end(fence) do { } while (0)
#endif
